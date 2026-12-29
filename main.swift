import AppKit
import WebKit
import UniformTypeIdentifiers
import CoreGraphics

enum Player: String {
    case music = "com.apple.Music", spotify = "com.spotify.client"
    var title: String { self == .music ? "Apple Music" : "Spotify" }
    var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
}

struct Track {
    let title: String, artist: String, source: String
    let playing: Bool
    var image: String = ""
    var url = ""
    var seconds = 0.0
}

func js(_ value: String) -> String {
    let data = try! JSONEncoder().encode(value)
    return String(decoding: data, as: UTF8.self)
}

func jpeg(_ bytes: Data) -> String {
    guard let original = NSImage(data: bytes), original.size.width > 0 else { return "" }
    let small = NSImage(size: NSSize(width: 900, height: 900))
    small.lockFocus()
    original.draw(in: NSRect(origin: .zero, size: small.size))
    small.unlockFocus()
    guard let tiff = small.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else { return "" }
    return "data:image/jpeg;base64," + data.base64EncodedString()
}

// Keep AppleScript on the main thread. Read only the source the user selected.
final class Reader {
    var key = "", image = ""
    var blocked = false
    var errorCode = 0
    func read(_ p: Player) -> Track {
        let idle = Track(title: "Ready when you are", artist: "Play a track in " + p.title, source: p.title, playing: false)
        let denied = Track(title: "Access needed", artist: "Check Privacy & Security → Automation", source: p.title, playing: false)
        if blocked { return denied }
        guard p.running else { key = ""; image = ""; return idle }
        let script = """
        if application id "\(p.rawValue)" is running then
            tell application id "\(p.rawValue)"
                with timeout of 2 seconds
                    set playback to player state
                    if playback is stopped then return {}
                    set t to current track
                    set a to ""
                    set b to ""
                    try
                        set a to artist of t as text
                        set b to album of t as text
                    end try
                    set coverURL to ""
                    \(p == .spotify ? "try\nset coverURL to artwork url of t as text\nend try" : "")
                    set pos to 0.0
                    try
                        set pos to player position as real
                    end try
                    return {(name of t as text), a, b, (playback is playing), coverURL, pos}
                end timeout
            end tell
        end if
        return {}
        """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: script)?.executeAndReturnError(&error), error == nil else {
            errorCode = (error?["NSAppleScriptErrorNumber"] as? NSNumber)?.intValue ?? -1
            if (error?["NSAppleScriptErrorNumber"] as? NSNumber)?.intValue == -1743 {
                blocked = true
                return denied
            }
            return Track(title: "Source unavailable", artist: "Check playback in " + p.title, source: p.title, playing: false)
        }
        errorCode = 0
        guard result.numberOfItems == 6, let name = result.atIndex(1)?.stringValue else { return idle }
        let artist = result.atIndex(2)?.stringValue ?? ""
        let album = result.atIndex(3)?.stringValue ?? ""
        let identity = [p.rawValue, name, artist, album].joined(separator: "\u{1f}")
        if identity != key {
            key = identity
            image = ""
            if p == .music && p.running {
                let art = """
                if application id "com.apple.Music" is running then
                    tell application id "com.apple.Music"
                        with timeout of 2 seconds
                            return raw data of artwork 1 of current track
                        end timeout
                    end tell
                end if
                """
                if let bytes = NSAppleScript(source: art)?.executeAndReturnError(&error).data, error == nil, !bytes.isEmpty {
                    image = jpeg(bytes)
                }
            }
        }
        return Track(title: name, artist: artist, source: p.title, playing: result.atIndex(4)?.booleanValue ?? false, image: image, url: result.atIndex(5)?.stringValue ?? "", seconds: result.atIndex(6)?.doubleValue ?? 0)
    }
}

final class ArtSession: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
final class WallpaperWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class Groove: NSObject, NSApplicationDelegate, WKNavigationDelegate, NSMenuDelegate {
    let updates = Updates()
    let images = URLSession(configuration:.ephemeral,delegate:ArtSession(),delegateQueue:nil)
    var artKey = "", cover = "", seconds = 0.0
    var offset = [0,0]

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    let view = WKWebView(frame: NSRect(x:0,y:0,width:1024,height:640))
    let window = WallpaperWindow(contentRect: NSRect(x:0,y:0,width:1,height:1), styleMask: [.borderless], backing: .buffered, defer: false)
    var reader = Reader()
    var source: Player? = .spotify
    let probe = CommandLine.arguments.contains("--spotify-check")
    let audit = CommandLine.arguments.contains("--verify-live")
    let auditEnd = Date().addingTimeInterval(600)
    var writtenFrame = -1
    var retry = Date.distantPast
    var activeTask: URLSessionDataTask?
    var report = "Connecting to Spotify…"
    var trackSerial = 0
    var polling = false
    var lastIdentity = ""
    let smoke = CommandLine.arguments.contains("--wallpaper-test")
    var dark = false, spinning = true, ready = false
    var display: NSNumber?
    var photo = "", previous = "", roomImage = ""
    var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.title = "◉"
        item.button?.toolTip = "Groove • Hide wallpaper or quit"
        window.isRestorable = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = wallpaperLevel
        window.animationBehavior = .none
        window.alphaValue = 0
        window.backgroundColor = .clear
        window.isOpaque = false
        menu.delegate = self
        item.menu = menu
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        view.navigationDelegate = self
        guard let file = Bundle.main.url(forResource: "Groove", withExtension: "html"),
              let url = URL(string: file.absoluteString + "#native") else { NSApp.terminate(nil); return }
        view.loadFileURL(url, allowingReadAccessTo: file)
        place()
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(visibility), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        let t = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.15
        timer = t
        if smoke {
            source = nil
            DispatchQueue.main.asyncAfter(deadline:.now()+3) { self.selfTest() }
        } else if probe {
            DispatchQueue.main.asyncAfter(deadline:.now()+300) { self.quit() }
        } else { updates.start() }
    }
    func id(_ s: NSScreen) -> NSNumber? { s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber }
    var wallpaperLevel: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
    }
    func safe(_ screen: NSScreen) -> Bool {
        window.level == wallpaperLevel && wallpaperLevel.rawValue < Int(CGWindowLevelForKey(.desktopIconWindow)) &&
        wallpaperLevel.rawValue < NSWindow.Level.normal.rawValue && window.ignoresMouseEvents &&
        !window.canBecomeKey && !window.canBecomeMain && window.frame.equalTo(screen.frame)
    }
    func place() {
        guard let s = NSScreen.screens.first(where: { id($0) == display }) ?? NSScreen.screens.first else { return }
        display = id(s)
        window.ignoresMouseEvents = true
        window.level = wallpaperLevel
        window.setFrame(s.frame, display: true)
        guard safe(s) else { window.orderOut(nil); return }
        window.order(.above, relativeTo: 0)
        if !safe(s) { window.orderOut(nil) }
    }
    func selfTest() {
        guard ready, let s = NSScreen.screens.first(where: { id($0) == display }), safe(s), window.isVisible,
              window.alphaValue == 0, item.button != nil else { exit(2) }
        menuNeedsUpdate(menu)
        guard let hide = menu.item(withTitle:"Hide wallpaper"), let quitItem = menu.item(withTitle:"Quit Groove"),
              quitItem.action == #selector(quit) else { exit(3) }
        menu.performActionForItem(at:menu.index(of:hide))
        guard !window.isVisible else { exit(4) }
        toggle()
        guard window.isVisible, safe(s) else { exit(5) }
        print("Desktop-only check passed. Frame \(window.frame), level \(window.level.rawValue), icons \(CGWindowLevelForKey(.desktopIconWindow)), click-through \(window.ignoresMouseEvents), hide/show passed.")
        fflush(stdout)
        menu.performActionForItem(at:menu.index(of:quitItem))
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        item.button?.performClick(nil)
        return false
    }
    @objc func changed() { if window.isVisible { place() } }
    @objc func visibility() {
        let visible = window.isVisible
        run("suspend(\(!visible))")
        if visible && ready { poll() }
    }
    func run(_ code: String) { if ready { view.evaluateJavaScript(code, completionHandler:nil) } }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        run("night(\(dark));backdrop(\(js(photo)))")
        if !roomImage.isEmpty { run("setRoom(\(js(roomImage)))") }
        if source == nil { run("demo(\(spinning))") }
        else { run("update('Connecting…','','Spotify',false,'')") }
        if !smoke && !probe {
            view.evaluateJavaScript("document.getElementById('deck').offsetWidth > 0") { result,_ in
                guard result as? Bool == true, let s = NSScreen.screens.first(where: { self.id($0) == self.display }), self.safe(s) else { self.window.orderOut(nil); return }
                self.window.alphaValue = 1
            }
        }
        previous = ""
        visibility()
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { ready = false; webView.reload() }
    func poll() {
        guard ready, window.isVisible, !polling, let player = source else { return }
        polling = true
        defer { polling = false }
        let track = reader.read(player)
        seconds = track.seconds.isFinite ? track.seconds : 0
        if track.url != artKey || (!track.url.isEmpty && cover.isEmpty && activeTask == nil && Date() >= retry) {
            activeTask?.cancel()
            activeTask = nil
            retry = Date().addingTimeInterval(12)
            artKey = track.url
            cover = ""
            previous = ""
            if let u = URL(string:track.url), u.scheme == "https", u.host == "i.scdn.co", u.path.hasPrefix("/image/"), u.port == nil, u.user == nil {
                activeTask = images.dataTask(with:u) { data,response,_ in
                    DispatchQueue.main.async {
                        guard self.artKey == track.url else { return }
                        self.activeTask = nil
                        guard let bytes = data, bytes.count <= 8000000, response?.mimeType?.hasPrefix("image/") == true else { return }
                        self.cover = jpeg(bytes)
                        self.previous = ""
                        self.poll()
                    }
                }
                activeTask?.resume()
            }
        }
        if reader.key != lastIdentity { trackSerial += 1; lastIdentity = reader.key }
        report = reader.blocked ? "Allow Groove → Spotify in Automation, then reselect Spotify" : track.title + " · " + track.artist
        let state = "update(\(js(track.title)),\(js(track.artist)),\(js(track.source)),\(track.playing),"
        if previous != state {
            previous = state
            run(state + js(track.image.isEmpty ? cover : track.image) + ")")
        }
        run("project(\(seconds))")
        if probe || (audit && Date() < auditEnd) {
            let summary = "track=\(trackSerial) title=\(!track.title.isEmpty && !reader.key.isEmpty) artist=\(!track.artist.isEmpty) playing=\(track.playing) seconds=\(Int(seconds)) host=\(URL(string: track.url)?.host ?? "-") coverBytes=\(cover.count) error=\(reader.errorCode)"
            view.evaluateJavaScript("[$('title').textContent === \(js(track.title)), $('artist').textContent === \(js(track.artist)), $('sleeve').style.backgroundImage === $('label').style.backgroundImage, document.body.classList.contains('on') === \(track.playing), $('label').style.backgroundImage.includes(\(js(String(cover.suffix(80))))), getComputedStyle($('spin')).animationPlayState === (\(track.playing) ? 'running' : 'paused')]") { value,_ in
                let checks = value as? [Bool] ?? []
                let line = summary + " rendered=\(checks.count == 6 && checks.allSatisfy{$0} && !self.cover.isEmpty)\n"
                print(line,terminator:""); fflush(stdout)
                if self.audit, self.writtenFrame != self.trackSerial, !self.cover.isEmpty, checks.count == 6, checks.allSatisfy({$0}),
                   let dir = CommandLine.arguments.last, dir.hasPrefix("/private/tmp/Groove-audit."), !dir.dropFirst(25).contains("/") {
                    self.writtenFrame = self.trackSerial
                    DispatchQueue.main.asyncAfter(deadline:.now()+2) {
                        let config = WKSnapshotConfiguration()
                        config.snapshotWidth = 800
                        self.view.takeSnapshot(with:config) { image,_ in
                            guard let data = image?.tiffRepresentation, let rep = NSBitmapImageRep(data:data),
                                  let jpg = rep.representation(using:.jpeg,properties:[.compressionFactor:0.92]) else { return }
                            try? jpg.write(to:URL(fileURLWithPath:dir).appendingPathComponent("wall.jpg"),options:.atomic)
                        }
                    }
                }
            }
        }
    }
    func add(_ title: String, _ action: Selector, _ checked: Bool = false, value: Any? = nil) {
        let entry = menu.addItem(withTitle:title, action:action, keyEquivalent:"")
        entry.target = self
        entry.state = checked ? .on : .off
        entry.representedObject = value
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(window.isVisible ? "Hide wallpaper" : "Show wallpaper", #selector(toggle))
        add("Quit Groove", #selector(quit))
        menu.items.last?.keyEquivalent = "q"
        menu.addItem(.separator())
        if source != nil {
            let line = menu.addItem(withTitle:String(report.prefix(64)),action:nil,keyEquivalent:"")
            line.isEnabled = false
        }
        add("Silent study", #selector(selectPlayer(_:)), source == nil)
        if source == nil { add(spinning ? "Pause study" : "Resume study", #selector(toggleSpin)) }
        for p in [Player.music, .spotify] { add(p.title, #selector(selectPlayer(_:)), source == p, value:p.rawValue) }
        menu.addItem(.separator())
        add(roomImage.isEmpty ? "My room · choose original portrait…" : "Return to studio", #selector(changeRoom))
        add("Night lighting", #selector(light), dark)
        add("Load synced lyrics for current track…", #selector(lyrics))
        add("Move projection up", #selector(shift(_:)), value:-5)
        add("Move projection down", #selector(shift(_:)), value:5)
        add("Choose background…", #selector(choose))
        if !photo.isEmpty { add("Reset background", #selector(reset)) }
        menu.addItem(.separator())
        for (index,s) in NSScreen.screens.enumerated() {
            add("\(index + 1)   " + s.localizedName, #selector(screen(_:)), display == id(s), value:id(s))
        }

        menu.addItem(.separator())
        add("Automatically check and download daily", #selector(automatic), updates.enabled)
        if updates.staged != nil { add("Show verified update in Finder…", #selector(revealUpdate)) }
        add(updates.status, #selector(checkNow))
    }
    @objc func selectPlayer(_ entry: NSMenuItem) {
        source = Player(rawValue: entry.representedObject as? String ?? "")
        reader = Reader()
        activeTask?.cancel(); activeTask = nil
        artKey = ""; cover = ""
        previous = ""
        if source == nil { run("demo(\(spinning))") }
        else { run("update('Waiting for playback','','',false,'')"); poll() }
    }
    @objc func toggleSpin() { spinning.toggle(); run("demo(\(spinning))") }
    @objc func light() { dark.toggle(); run("night(\(dark))"); aim() }
    func aim() {
        let delta = offset[dark ? 1 : 0]
        run("position(\(dark ? 53 : 47),\(48+delta),\(dark ? -7 : 7))")
    }
    @objc func shift(_ entry:NSMenuItem) {
        let i = dark ? 1 : 0
        offset[i] = max(-26,min(26,offset[i] + (entry.representedObject as? Int ?? 0)))
        aim()
    }
    @objc func lyrics() {
        let panel = NSOpenPanel()
        NSApp.activate(ignoringOtherApps:true)
        let original = reader.key
        guard panel.runModal() == .OK, original == reader.key, let url = panel.url, url.pathExtension.lowercased() == "lrc",
              let text = try? String(contentsOf:url,encoding:.utf8), text.utf8.count < 500000 else { return }
        run("importLRC(\(js(text)));project(\(seconds))")
    }
    @objc func changeRoom() {
        if roomImage.isEmpty {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.jpeg]
            NSApp.activate(ignoringOtherApps:true)
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard let bytes = try? Data(contentsOf:url,options:.mappedIfSafe), bytes.count < 10000000,
                  let image = NSBitmapImageRep(data:bytes), image.pixelsWide == 1152, image.pixelsHigh == 2048 else {
                let alert = NSAlert()
                alert.messageText = "Select the original 1152 × 2048 room JPEG."
                alert.runModal()
                return
            }
            roomImage = "data:image/jpeg;base64," + bytes.base64EncodedString()
        } else { roomImage = "" }
        run("setRoom(\(js(roomImage)))")
        aim()
    }
    @objc func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.jpeg, .png, .heic]
        NSApp.activate(ignoringOtherApps:true)
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf:url),
              let type = NSBitmapImageRep(data:data)?.representation(using:.jpeg, properties:[.compressionFactor:0.88]) else { return }
        photo = "data:image/jpeg;base64," + type.base64EncodedString()
        run("backdrop(\(js(photo)))")
    }
    @objc func reset() { photo = ""; run("backdrop('')") }
    @objc func screen(_ entry: NSMenuItem) { display = entry.representedObject as? NSNumber; place() }
    @objc func toggle() { if window.isVisible { window.orderOut(nil) } else { place() } }
    @objc func automatic() { updates.enabled.toggle(); updates.start() }
    @objc func revealUpdate() { updates.reveal() }
    @objc func checkNow() { updates.check(true) }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = Groove()
app.delegate = delegate
app.run()
