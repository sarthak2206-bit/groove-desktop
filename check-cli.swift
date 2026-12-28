import Foundation
@main struct CheckCLI {
    static func main() throws {
        let home = CommandLine.arguments[1]
        let path = try Updates.cli(home: home)
        precondition(path == home + "/Library/Application Support/Groove/GitHubCLI/gh")
        print("Per-user CLI discovery and checksum passed")
        let hash = URL(fileURLWithPath:path+".sha256")
        let original = try Data(contentsOf:hash)
        defer { try? original.write(to:hash) }
        try Data("invalid".utf8).write(to:hash)
        do { _ = try Updates.cli(home: home); fatalError("invalid digest allowed") }
        catch UpdateFailure.invalid { print("Corrupted manifest rejected") }
    }
}
