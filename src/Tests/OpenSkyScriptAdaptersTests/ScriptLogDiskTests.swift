// Four files are kept per script log (docs/skyrim/scripting/papyrus-log.md#user-logs).

import Foundation
@testable import OpenSkyScriptAdapters
import OpenSkyScripting
import Testing

@MainActor
struct ScriptLogDiskTests {
    @Test func theOldFilesMoveUp() throws {
        let folder = URL.temporaryDirectory.appending(
            path: "ScriptLogDiskTests-\(ProcessInfo.processInfo.globallyUniqueString)",
            directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: folder) }
        let disk = ScriptLogDisk(folder: folder)
        for number in 1 ... 5 {
            disk.begin(.user("Quests"), line: "file \(number)")
        }
        disk.append("more", to: .user("Quests"))
        disk.begin(.main, line: "main")
        disk.finish()

        func text(_ path: String) throws -> String {
            try String(contentsOf: folder.appending(path: path), encoding: .utf8)
        }
        #expect(try text("User/Quests.0.log") == "file 5\nmore\n")
        #expect(try text("User/Quests.1.log") == "file 4\n")
        #expect(try text("User/Quests.3.log") == "file 2\n")
        #expect(try text("Papyrus.0.log") == "main\n")
        let names = try FileManager.default.contentsOfDirectory(
            atPath: folder.appending(path: "User").path(percentEncoded: false)
        )
        #expect(names.count == 4)
    }

    /// The game goes on without a log when the folder cannot be made.
    @Test func aFolderThatCannotBeMadeWritesNothing() throws {
        #expect(ScriptLogDisk.defaultFolder.path(percentEncoded: false)
            .hasSuffix("/OpenSky/Logs/Script/"))
        let file = URL.temporaryDirectory.appending(
            path: "ScriptLogDiskTests-\(ProcessInfo.processInfo.globallyUniqueString)"
        )
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("taken".utf8).write(to: file)
        let disk = ScriptLogDisk(folder: file)
        disk.begin(.main, line: "main")
        disk.append("more", to: .main)
        disk.finish()
        #expect(try String(contentsOf: file, encoding: .utf8) == "taken")
    }
}
