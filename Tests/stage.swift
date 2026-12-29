import Foundation
@main struct StageTest {
    static func main() throws {
        let here = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        let release = try Data(contentsOf:here.appendingPathComponent("approved.json"))
        let js = here.appendingPathComponent("release.js")
        let bytes = try Data(contentsOf:here.appendingPathComponent("approved.zip"))
        let root = here.appendingPathComponent("test-data")
        let current = try Updates.select(release,"0.1.2",js)
        precondition(current == nil)
        let pkg = try Updates.select(release,"0.1.1",js)!
        precondition(pkg.next == "0.1.2" && pkg.file == "Groove-0.1.2-arm64.zip")
        // Invoke the actual startup and scheduled-check path in an isolated preferences domain.
        let domain = "groove.ci." + UUID().uuidString
        let prefs = UserDefaults(suiteName:domain)!
        defer { prefs.removePersistentDomain(forName:domain) }
        let startup = here.appendingPathComponent("startup")
        var gets = 0, requests = 0
        let app = Updates(preferences:prefs,detect:{
            requests += 1
            return try Updates.select(release,"0.1.1",js)
        },folder:{startup},retrieve:{ asset in
            precondition(asset.id == pkg.id)
            gets += 1
            return bytes
        })
        func waitForIdle() {
            let timeout = Date().addingTimeInterval(10)
            while app.busy && Date() < timeout { RunLoop.main.run(until:Date().addingTimeInterval(0.02)) }
            precondition(!app.busy)
        }
        prefs.set(true,forKey:"checkReleases")
        app.start()
        precondition(!app.enabled && !app.busy && requests == 0)
        app.enabled = true
        app.start()
        app.check(false)
        waitForIdle()
        precondition(requests == 1 && gets == 1 && app.staged?.lastPathComponent == pkg.file)
        app.timer!.fire()
        waitForIdle()
        precondition(requests == 2 && gets == 1)
        app.enabled = false
        app.start()
        app.check(false)
        precondition(!app.busy && requests == 2)
        print("Updates.start: old check-only consent ignored, opt-in auto-staged, simultaneous trigger coalesced, timer reused ZIP, opt-out stopped requests.")
        var opted = false, count = 0
        func run() throws -> URL? {
            try Updates.stage(pkg,root:root,consent:{opted}) { count += 1; return bytes }
        }
        let off = try run()
        precondition(off == nil && count == 0)
        opted = true
        do {
            _ = try Updates.stage(pkg,root:root,consent:{opted}) { throw UpdateFailure.access }
            fatalError("failure swallowed")
        } catch UpdateFailure.access {}
        do {
            var broken = bytes
            broken[99] ^= 1
            _ = try Updates.stage(pkg,root:root,consent:{opted}) { broken }
            fatalError("tamper accepted")
        } catch UpdateFailure.invalid {}
        let file = try run()!
        let again = try run()
        precondition(again == file && count == 1)
        print("Mac 0.1.1 → \(pkg.file) opted out=0, opted in=1, recheck=0 extra downloads. Transport failure and bad digest rejected.")
        try Data([0]).write(to:file)
        let repaired = try run()
        let saved = try Data(contentsOf:file)
        precondition(repaired == file && count == 2 && saved == bytes)
        print("Mac revalidated cache and repaired corrupted ZIP.")
    }
}