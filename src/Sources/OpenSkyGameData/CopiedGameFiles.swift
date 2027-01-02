// The game files a player copies into the app's own folder, as on iPhone. The player may
// drop the install folder, its Data folder, or the loose files, so the search looks for
// the files and not for one fixed path.

public import Foundation
import OpenSkyFormatsCore

nonisolated public struct CopiedGameFiles: Equatable, Sendable {
    /// The folder that holds `Data`, or the same folder when the files lie loose.
    public let installURL: URL
    public let dataURL: URL

    /// The name of the empty note that marks the place in Finder and in the Files app.
    public static let noteName = "Drop your Skyrim Special Edition folder here.txt"
    static let note = """
    Copy your own Skyrim Special Edition folder to this place.

    Mac: connect the iPhone with a cable. In Finder, select the iPhone, open Files,
    and drag the folder onto OpenSky.
    Windows: connect the iPhone with a cable. In the Apple Devices app, select the
    iPhone, open Files, and drag the folder onto OpenSky.

    In Steam, right-click the game and choose Manage > Browse local files to find it.
    """

    /// The size of a full install, measured on version 1.6 with its free add-ons.
    public static let expectedBytes: Int64 = 16_200_000_000

    /// How deep a dropped folder may hold the files: `Skyrim Special Edition/Data`.
    private static let searchDepth = 2

    /// Makes the folder ready: writes the note, and keeps the copied game out of the
    /// iPhone backup, because the player still has it on the computer.
    public static func prepare(folder: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let noteURL = folder.appending(path: noteName, directoryHint: .notDirectory)
        if !fileManager.fileExists(atPath: noteURL.path(percentEncoded: false)) {
            try Data(note.utf8).write(to: noteURL)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = folder
        try excluded.setResourceValues(values)
    }

    /// The first folder below `folder` with game files in it, or nil. A copy in progress
    /// counts from its first plugin or archive.
    public static func find(in folder: URL, fileManager: FileManager = .default) -> Self? {
        var level = [folder]
        for _ in 0 ... searchDepth {
            var next: [URL] = []
            for candidate in level {
                let names = contents(of: candidate, fileManager: fileManager)
                if names.contains(where: isGameFile) {
                    let isData = candidate != folder
                        && candidate.lastPathComponent.lowercased() == "data"
                    return Self(
                        installURL: isData ? candidate.deletingLastPathComponent() : candidate,
                        dataURL: candidate
                    )
                }
                next += names.map { candidate.appending(path: $0, directoryHint: .isDirectory) }
                    .filter { isFolder($0, fileManager: fileManager) }
            }
            level = next
        }
        return nil
    }

    private static func isGameFile(_ name: String) -> Bool {
        let name = name.lowercased()
        return ArchiveLoadOrder.officialPlugins.contains { $0.lowercased() == name }
            || (name.hasPrefix("skyrim - ") && name.hasSuffix(".bsa"))
    }

    public static func contents(of folder: URL, fileManager: FileManager = .default) -> [String] {
        let path = folder.path(percentEncoded: false)
        return (attemptIfPresent { try fileManager.contentsOfDirectory(atPath: path) } ?? [])
            .sorted()
    }

    private static func isFolder(_ url: URL, fileManager: FileManager) -> Bool {
        var isDirectory = ObjCBool(false)
        let path = url.path(percentEncoded: false)
        return unsafe fileManager.fileExists(atPath: path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }
}
