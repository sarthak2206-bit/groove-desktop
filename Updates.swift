import AppKit
import JavaScriptCore
import CryptoKit

enum UpdateFailure: Error { case access, invalid, unavailableCLI }

struct Package {
    let file: String, id: Int, size: Int, digest: String, next: String
}

final class Updates {
    private let preferences: UserDefaults
    private let detect: () throws -> Package?
    private let folder: () throws -> URL
    private let retrieve: (Package) throws -> Data
    init(preferences:UserDefaults = .standard,
         detect:@escaping () throws -> Package? = Updates.latest,
         folder:@escaping () throws -> URL = Updates.root,
         retrieve:@escaping (Package) throws -> Data = { try Updates.api("releases/assets/\($0.id)",binary:true) }) {
        self.preferences = preferences
        self.detect = detect
        self.folder = folder
        self.retrieve = retrieve
    }
    var busy = false
    var staged: URL?
    var status = "Check for Updates…"
    var timer: Timer?
    var enabled: Bool {
        get { preferences.bool(forKey: "stageReleasesV1") }
        set { preferences.set(newValue, forKey: "stageReleasesV1") }
    }
    func start() {
        timer?.invalidate()
        guard enabled else { return }
        check(false)
        timer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in self?.check(false) }
    }

    static func cli(home: String = NSHomeDirectory()) throws -> String {
        let folder = URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Groove/GitHubCLI")
        let binary = folder.appendingPathComponent("gh")
        if FileManager.default.fileExists(atPath:binary.path) {
            let manifest = folder.appendingPathComponent("gh.sha256")
            for url in [folder.deletingLastPathComponent(), folder, binary, manifest] {
                let attributes = try FileManager.default.attributesOfItem(atPath:url.path)
                let expected: FileAttributeType = (url == binary || url == manifest) ? .typeRegular : .typeDirectory
                guard attributes[.type] as? FileAttributeType == expected,
                      (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                      let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue,
                      (mode & 0o022) == 0 else { throw UpdateFailure.invalid }
            }
            guard
                  FileManager.default.isExecutableFile(atPath:binary.path),
                  let checksum = try? String(contentsOf:manifest,encoding:.utf8).split(separator:" ").first,
                  let data = try? Data(contentsOf:binary, options:.mappedIfSafe),
                  SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined() == String(checksum)
            else { throw UpdateFailure.invalid }
            return binary.path
        }
        guard let existing = ["/opt/homebrew/bin/gh","/usr/local/bin/gh"].first(where: {FileManager.default.isExecutableFile(atPath:$0)}) else { throw UpdateFailure.unavailableCLI }
        return existing
    }
    // Keep authentication in GitHub CLI. No shell, token, user-supplied URL or downloaded script.
    static func api(_ endpoint: String, binary: Bool = false) throws -> Data {
        let source = try command(["auth","status","--active","--hostname","github.com","--json","hosts","--jq",".hosts[\"github.com\"][] | select(.active) | .tokenSource"])
        guard String(decoding:source, as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines) == "keyring" else { throw UpdateFailure.access }
        var args = ["api","--hostname","github.com","repos/sarthak2206-bit/groove-desktop/" + endpoint]
        if binary { args += ["-H","Accept: application/octet-stream"] }
        return try command(args)
    }
    private static func command(_ args: [String]) throws -> Data {
        let p = Process(), pipe = Pipe()
        let gh = try cli()
        p.executableURL = URL(fileURLWithPath:gh)
        p.arguments = args
        p.environment = ["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin","GH_PROMPT_DISABLED":"1","GH_NO_UPDATE_NOTIFIER":"1"]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        try p.run()
        DispatchQueue.global().asyncAfter(deadline:.now()+60) { if p.isRunning { p.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateFailure.access }
        return data
    }
    static func latest() throws -> Package? {
        guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              let url = Bundle.main.url(forResource:"release", withExtension:"js") else { throw UpdateFailure.invalid }
        return try select(api("releases/latest"), version, url)
    }
    static func select(_ response:Data, _ version:String, _ url:URL) throws -> Package? {
        guard let obj = try JSONSerialization.jsonObject(with:response) as? [String:Any],
              let context = JSContext() else { throw UpdateFailure.invalid }
        context.evaluateScript(try String(contentsOf:url, encoding:.utf8))
        guard let result = context.objectForKeyedSubscript("selectRelease")?.call(withArguments:[obj,version]),
              !result.isNull, !result.isUndefined, let row = result.toDictionary() else { throw UpdateFailure.invalid }
        if row["current"] as? Bool == true { return nil }
        guard let name = row["file"] as? String, let id = row["id"] as? Int,
              let count = row["size"] as? Int, let hash = row["digest"] as? String,
              let next = row["next"] as? String else { throw UpdateFailure.invalid }
        return Package(file:name,id:id,size:count,digest:hash,next:next)
    }
    static func stage(_ package:Package, root:URL, consent:()->Bool, fetch:() throws ->Data) throws -> URL? {
        guard consent() else { return nil }
        let fm = FileManager.default
        let directory = root.appendingPathComponent(package.digest)
        try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let file = directory.appendingPathComponent(package.file)
        func verify(_ data:Data) -> Bool {
            data.count == package.size && data.starts(with:[0x50,0x4b,3,4]) &&
            SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined() == package.digest
        }
        if fm.fileExists(atPath:file.path) {
            let attrs = try fm.attributesOfItem(atPath:file.path)
            guard (attrs[.type] as? FileAttributeType) == .typeRegular else { throw UpdateFailure.invalid }
            if verify(try Data(contentsOf:file)) { return file }
            try fm.moveItem(at:file,to:directory.appendingPathComponent("damaged-"+UUID().uuidString))
        }
        let bytes = try fetch()
        guard verify(bytes) else { throw UpdateFailure.invalid }
        guard consent() else { return nil }
        let temp = directory.appendingPathComponent(UUID().uuidString + ".part")
        defer { try? fm.removeItem(at:temp) }
        try bytes.write(to:temp,options:.withoutOverwriting)
        guard verify(try Data(contentsOf:temp)), consent() else { throw UpdateFailure.invalid }
        try fm.moveItem(at:temp,to:file)
        return file
    }

    static func root() throws -> URL {
        try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("Groove/Updates")
    }
    func check(_ manual:Bool) {
        guard !busy, manual || enabled else { return }
        busy = true
        status = "Checking private releases…"
        DispatchQueue.global(qos:.utility).async {
            do {
                guard let pkg = try self.detect() else {
                    DispatchQueue.main.async {
                        self.busy = false
                        self.staged = nil
                        self.status = "Up to date · Check again"
                        if manual { self.notice("Groove is up to date.") }
                    }
                    return
                }
                DispatchQueue.main.async {
                    if manual && !self.enabled && !self.confirm(pkg) {
                        self.busy = false
                        self.status = "Groove \(pkg.next) available · Check again"
                        return
                    }
                    self.status = "Verifying download · \(pkg.next)"
                    DispatchQueue.global(qos:.utility).async {
                        do {
                            let file = try Updates.stage(pkg,root:self.folder(),consent:{manual || self.enabled}) {
                                try self.retrieve(pkg)
                            }
                            DispatchQueue.main.async {
                                self.busy = false
                                self.staged = file
                                self.status = file == nil ? "Check for Updates…" : "Groove \(pkg.next) ready · Check again"
                                if manual, file != nil { self.reveal() }
                            }
                        } catch { self.failed(error,manual) }
                    }
                }
            } catch { self.failed(error,manual) }
        }
    }
    func failed(_ error:Error,_ manual:Bool) {
        DispatchQueue.main.async {
            self.busy = false
            self.staged = nil
            self.status = "Update unavailable · Retry…"
            if manual {
                switch error as? UpdateFailure {
                case .invalid: self.notice("GitHub CLI, metadata or archive failed integrity checks.")
                case .unavailableCLI: self.notice("Use install-gh.sh from the private source to install GitHub CLI for this account.")
                default: self.notice("Check GitHub CLI sign-in via Keychain, repository access, network and free space. No installation occurred.")
                }
            }
        }
    }
    func confirm(_ pkg:Package) -> Bool {
        let dialog = NSAlert()
        dialog.messageText = "Download Groove \(pkg.next) for review?"
        dialog.addButton(withTitle:"Download")
        dialog.addButton(withTitle:"Cancel")
        return dialog.runModal() == .alertFirstButtonReturn
    }
    func notice(_ message:String) {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
    }
    func reveal() {
        guard let url = staged, !busy else { return }
        guard let bytes = try? Data(contentsOf:url),
              SHA256.hash(data:bytes).map({String(format:"%02x",$0)}).joined() == url.deletingLastPathComponent().lastPathComponent else {
            staged = nil
            status = "Archive missing or changed · Retry…"
            notice("Choose Check for Updates to repair the download.")
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        notice("Review the private release and verify its checksum. Quit Groove, expand the ZIP separately, and keep the old app as a backup before replacing it. If launch fails, restore the backup. This personal build is ad hoc signed.")
    }
}
