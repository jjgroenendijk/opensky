// The check of game files copied to a phone. It needs no program file, names each
// missing file, and finds a file whose copy stopped halfway.

public import Foundation
import OpenSkyFormatsCore
public import OpenSkyGameData

nonisolated extension GameInstallCheck {
    private static let copyFix = "Copy it again from your computer"

    /// Runs off the main actor: it reads the file table of every archive.
    @concurrent
    public static func check(copied files: CopiedGameFiles) async -> GameInstallSummary {
        run(copied: files)
    }

    public static func run(
        copied files: CopiedGameFiles, fileManager: FileManager = .default
    ) -> GameInstallSummary {
        var summary = scan(dataURL: files.dataURL, fileManager: fileManager)
        // The Steam advice of the Mac check does not help on a phone.
        summary.problems = summary.problems.map { problem in
            GameInstallProblem(
                kind: problem.kind, subject: problem.subject,
                message: problem.message, fix: copyFix
            )
        }
        let names = attemptIfPresent {
            try fileManager.contentsOfDirectory(
                atPath: files.dataURL.path(percentEncoded: false)
            )
        } ?? []
        summary.problems += missingFiles(in: names)
        let unreadable = Set(summary.problems.map(\.subject))
        for name in names.sorted() where !unreadable.contains(name) {
            let url = files.dataURL.appending(path: name, directoryHint: .notDirectory)
            guard attempt({ try isCutShort(url) }) ?? true else { continue }
            summary.problems.append(GameInstallProblem(
                kind: .incompleteFile, subject: name,
                message: "\(name) was copied only in part", fix: copyFix
            ))
        }
        return summary
    }

    /// The shared scan already names a missing required master.
    private static func missingFiles(in names: [String]) -> [GameInstallProblem] {
        let present = Set(names.map { $0.lowercased() })
        let expected = ArchiveLoadOrder.officialPlugins.filter { !requiredMasters.contains($0) }
            + ArchiveLoadOrder.requiredResourceArchives
        var missing = expected.filter { !present.contains($0.lowercased()) }
        let hasVoices = present.contains {
            $0.hasPrefix("skyrim - voices") && $0.hasSuffix(".bsa")
        }
        if !hasVoices {
            missing.append("Skyrim - Voices_en0.bsa")
        }
        return missing.map {
            GameInstallProblem(
                kind: .missingFile, subject: $0, message: "\($0) is missing", fix: copyFix
            )
        }
    }

    /// True when a plugin or archive describes more bytes than the file holds.
    private static func isCutShort(_ url: URL) throws -> Bool {
        switch url.pathExtension.lowercased() {
        case "bsa":
            let size = try Data(contentsOf: url, options: .alwaysMapped).count
            let end = try BSAArchive(url: url).entries
                .map { Int($0.offset) + Int($0.packedSize) }.max() ?? 0
            return end > size
        case "esm", "esp", "esl":
            return try isPluginCutShort(Data(contentsOf: url, options: .alwaysMapped))
        default:
            return false
        }
    }

    /// Walks the top level of a plugin: one `TES4` record, then groups to the end of the
    /// file (docs/skyrim/formats/esm.md). A group's size counts its own header; a record's does
    /// not.
    private static func isPluginCutShort(_ data: Data) throws -> Bool {
        let headerSize = 24
        var offset = 0
        while offset < data.count {
            guard offset + headerSize <= data.count else { return true }
            var reader = BinaryReader(data, offset: offset)
            let isGroup = try reader.read(count: 4) == Data("GRUP".utf8)
            let size = try Int(reader.readUInt32())
            let step = isGroup ? size : size + headerSize
            guard step >= headerSize else { return true }
            offset += step
        }
        return offset > data.count
    }
}
