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