import AppKit
import JavaScriptCore
import CryptoKit

enum UpdateFailure: Error { case access, invalid, unavailableCLI }

struct Package {
    let file: String, id: Int, size: Int, digest: String, next: String
}

final class Updates {
    var busy = false
    var available: Package?
    var status = "Check for Updates…"
    var timer: Timer?
    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "checkReleases") }
        set { UserDefaults.standard.set(newValue, forKey: "checkReleases") }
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
        let p = Process(), pipe = Pipe()
        let gh = try cli()
        p.executableURL = URL(fileURLWithPath:gh)
        p.arguments = ["api","--hostname","github.com","repos/sarthak2206-bit/groove-desktop/" + endpoint]
        if binary { p.arguments! += ["-H","Accept: application/octet-stream"] }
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
        let response = try api("releases/latest")
        guard let obj = try JSONSerialization.jsonObject(with: response) as? [String:Any],
              let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              let url = Bundle.main.url(forResource:"release", withExtension:"js"),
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
    func check(_ manual: Bool) {
        guard !busy else { return }
        busy = true
        status = "Checking releases…"
        DispatchQueue.global(qos:.utility).async {
            let result = Result { try Updates.latest() }
            DispatchQueue.main.async {
                self.busy = false
                self.available = nil
                switch result {
                case .success(let package):
                    self.available = package
                    self.status = package.map { "Download Groove \($0.next)…" } ?? "Up to date · Check again"
                    if manual {
                        if package != nil { self.download() } else { self.notice("Groove is up to date.") }
                    }
                case .failure(let error):
                    self.status = "Update unavailable · Retry…"
                    if manual {
                        switch error as? UpdateFailure {
                        case .invalid: self.notice("GitHub CLI integrity or release metadata validation failed.")
                        case .unavailableCLI: self.notice("Use install-gh.sh from the private Groove source to install GitHub CLI for this Mac user.")
                        default: self.notice("Check GitHub CLI sign-in and access to the private Groove repository. See Private releases in README.")
                        }
                    }
                }
            }
        }
    }
    func notice(_ message:String) {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
    }
    func download() {
        guard !busy, let pkg = available else { return }
        let a = NSAlert()
        a.messageText = "Download Groove \(pkg.next)?"
        a.informativeText = "Check the private release in GitHub first. The archive will be verified against GitHub’s SHA-256 digest. This personal build is ad hoc signed and requires manual installation."
        a.addButton(withTitle:"Download")
        a.addButton(withTitle:"Cancel")
        a.addButton(withTitle:"View release")
        NSApp.activate(ignoringOtherApps:true)
        let answer = a.runModal()
        if answer == .alertThirdButtonReturn {
            NSWorkspace.shared.open(URL(string:"https://github.com/sarthak2206-bit/groove-desktop/releases/tag/v" + pkg.next)!)
        }
        guard answer == .alertFirstButtonReturn else { return }
        busy = true
        DispatchQueue.global(qos:.utility).async {
            do {
                let bytes = try Updates.api("releases/assets/\(pkg.id)",binary:true)
                guard bytes.count == pkg.size, SHA256.hash(data:bytes).map({ String(format:"%02x",$0) }).joined() == pkg.digest else { throw UpdateFailure.invalid }
                let root = try FileManager.default.url(for:.downloadsDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
                let url = root.appendingPathComponent(pkg.file)
                try bytes.write(to:url, options:.withoutOverwriting)
                DispatchQueue.main.async {
                    self.busy = false
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    self.notice("Verified download. Quit Groove, expand the ZIP, then replace Groove.app in Applications after reviewing the release. Keep the old copy for rollback.")
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.notice("Could not stage the update. Check access, archive integrity and whether this ZIP already exists in Downloads.")
                }
            }
        }
    }
}
