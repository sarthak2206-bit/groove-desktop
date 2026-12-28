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
    func read(_ p: Player) -> Track {
        let idle = Track(title: "Ready when you are", artist: "Play a track in " + p.title, source: p.title, playing: false)
        let denied = Track(title: "Access needed", artist: "Check Privacy & Security → Automation", source: p.title, playing: false)
        if blocked { return denied }
        guard p.running else { key = ""; image = ""; return idle }
        let script = """
        if application id "\(p.rawValue)" is running then
            tell application id "\(p.rawValue)"
                with timeout of 2 seconds
                    if player state is stopped then return {}
                    set t to current track
                    set a to ""
                    set b to ""
                    try
                        set a to artist of t as text
                        set b to album of t as text
                    end try
                    set coverURL to ""
                    \(p == .spotify ? "try\nset coverURL to artwork url of t\nend try" : "")
                    return {name of t as text, a, b, player state is playing, coverURL, player position}
                end timeout
            end tell
        end if
        return {}
        """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: script)?.executeAndReturnError(&error), error == nil else {
            if (error?["NSAppleScriptErrorNumber"] as? NSNumber)?.intValue == -1743 {
                blocked = true
                return denied
            }
            return Track(title: "Source unavailable", artist: "Check playback in " + p.title, source: p.title, playing: false)
        }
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
    let view = WKWebView(frame: .zero)
    let window = WallpaperWindow(contentRect: NSRect(x:0,y:0,width:1,height:1), styleMask: [.borderless], backing: .buffered, defer: false)
    var reader = Reader()
    var source: Player?
    let smoke = CommandLine.arguments.contains("--wallpaper-test")
    var dark = false, spinning = true, ready = false
    var display: NSNumber?
    var photo = "", previous = ""
    var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.title = "◉"
        item.button?.toolTip = "Groove • Hide wallpaper or quit"
        window.isRestorable = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = wallpaperLevel
        window.animationBehavior = .none
        if smoke { window.alphaValue = 0 }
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
            DispatchQueue.main.asyncAfter(deadline:.now()+1) { self.selfTest() }
        } else { updates.start() }
    }
    func id(_ s: NSScreen) -> NSNumber? { s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber }
    var wallpaperLevel: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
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
        guard let s = NSScreen.screens.first(where: { id($0) == display }), safe(s), window.isVisible,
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
        quit()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        item.button?.performClick(nil)
        return false
    }
    @objc func changed() { if window.isVisible { place() } }
    @objc func visibility() {
        let visible = window.occlusionState.contains(.visible)
        run("suspend(\(!visible))")
        if visible { poll() }
    }
    func run(_ code: String) { if ready { view.evaluateJavaScript(code, completionHandler:nil) } }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        run("night(\(dark));backdrop(\(js(photo)));demo(\(spinning))")
        previous = ""
        visibility()
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { ready = false; webView.reload() }
    func poll() {
        guard ready, window.occlusionState.contains(.visible), let player = source else { return }
        let track = reader.read(player)
        seconds = track.seconds.isFinite ? track.seconds : 0
        if track.url != artKey {
            artKey = track.url
            cover = ""
            previous = ""
            if let u = URL(string:track.url), u.scheme == "https", u.host == "i.scdn.co", u.path.hasPrefix("/image/"), u.port == nil, u.user == nil {
                images.dataTask(with:u) { data,response,_ in
                    guard let bytes = data, bytes.count <= 8000000, response?.mimeType?.hasPrefix("image/") == true else { return }
                    DispatchQueue.main.async {
                        guard self.artKey == track.url else { return }
                        self.cover = jpeg(bytes)
                        self.previous = ""
                        self.poll()
                    }
                }.resume()
            }
        }
        let state = "update(\(js(track.title)),\(js(track.artist)),\(js(track.source)),\(track.playing),"
        if previous != state {
            previous = state
            run(state + js(track.image.isEmpty ? cover : track.image) + ")")
        }
        run("project(\(seconds))")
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
        add("Silent study", #selector(selectPlayer(_:)), source == nil)
        if source == nil { add(spinning ? "Pause study" : "Resume study", #selector(toggleSpin)) }
        for p in [Player.music, .spotify] { add(p.title, #selector(selectPlayer(_:)), source == p, value:p.rawValue) }
        menu.addItem(.separator())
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
        add("Daily update checks", #selector(automatic), updates.enabled)
        add(updates.status, #selector(checkNow))
    }
    @objc func selectPlayer(_ entry: NSMenuItem) {
        source = Player(rawValue: entry.representedObject as? String ?? "")
        reader = Reader()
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
    @objc func checkNow() { if updates.available != nil { updates.download() } else { updates.check(true) } }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = Groove()
app.delegate = delegate
app.run()
