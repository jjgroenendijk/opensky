// Finding and checking game files a player copied to a phone, over folders built in code.

import Foundation
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyLaunch
import Testing

struct CopiedGameFilesTests {
    private static let plugins = [
        "Skyrim.esm", "Update.esm", "Dawnguard.esm", "HearthFires.esm", "Dragonborn.esm"
    ]
    private static let archives = [
        "Misc", "Shaders", "Interface", "Animations", "Meshes0", "Meshes1", "Sounds",
        "Voices_de0", "Textures0", "Textures1", "Textures2", "Textures3", "Textures4",
        "Textures5", "Textures6", "Textures7", "Textures8"
    ].map { "Skyrim - \($0).bsa" }

    /// A Documents folder, removed by `remove`.
    private struct Documents {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "Copied-\(UUID().uuidString)", directoryHint: .isDirectory)

        init() throws {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        func folder(_ path: String) throws -> URL {
            let folder = url.appending(path: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true
            )
            return folder
        }

        func remove() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func archive() -> Data {
        var fixture = BSAFixture()
        fixture.files = [.init(folder: "textures", name: "a.dds", stored: Data(count: 64))]
        return fixture.build()
    }

    private static func fill(_ folder: URL) throws {
        for name in plugins {
            try ESMFixture.tes4(recordCount: 1).write(to: folder.appending(path: name))
        }
        for name in archives {
            try archive().write(to: folder.appending(path: name))
        }
    }

    @Test(arguments: ["Skyrim Special Edition/Data", "Data", "data", "My Files/Skyrim/Data"])
    func aDroppedFolderIsFound(path: String) async throws {
        let documents = try Documents()
        defer { documents.remove() }
        let data = try documents.folder(path)
        try Self.fill(data)
        let found = CopiedGameFiles.find(in: documents.url)
        // Three folders deep is past the search.
        guard path.split(separator: "/").count < 3 else {
            #expect(found == nil)
            return
        }
        let files = try #require(found)
        #expect(files.dataURL.standardizedFileURL.path == data.standardizedFileURL.path)
        #expect(
            files.installURL.standardizedFileURL.path
                == data.deletingLastPathComponent().standardizedFileURL.path
        )
        #expect(await GameInstallCheck.check(copied: files).problems.isEmpty)
    }

    @Test func looseFilesAreFound() throws {
        let documents = try Documents()
        defer { documents.remove() }
        try Self.fill(documents.url)
        let files = try #require(CopiedGameFiles.find(in: documents.url))
        #expect(files.installURL == files.dataURL)
        #expect(files.progress().bytes > 0)
    }

    @Test func theNoteAloneIsNotAGame() throws {
        let documents = try Documents()
        defer { documents.remove() }
        try CopiedGameFiles.prepare(folder: documents.url)
        let names = try FileManager.default.contentsOfDirectory(atPath: documents.url.path)
        #expect(names == [CopiedGameFiles.noteName])
        #expect(CopiedGameFiles.find(in: documents.url) == nil)
        let values = try documents.url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func everyMissingFileIsNamed() throws {
        let documents = try Documents()
        defer { documents.remove() }
        try Self.fill(documents.url)
        let removed = ["Update.esm", "Dragonborn.esm", "Skyrim - Sounds.bsa", Self.archives[7]]
        for name in removed {
            try FileManager.default.removeItem(at: documents.url.appending(path: name))
        }
        let files = try #require(CopiedGameFiles.find(in: documents.url))
        let problems = GameInstallCheck.run(copied: files).problems
        #expect(problems.map(\.subject) == [
            "Update.esm", "Dragonborn.esm", "Skyrim - Sounds.bsa", "Skyrim - Voices_en0.bsa"
        ])
        #expect(problems.allSatisfy { $0.fix == "Copy it again from your computer" })
    }

    @Test func aHalfCopiedArchiveAndPluginAreNamed() throws {
        let documents = try Documents()
        defer { documents.remove() }
        try Self.fill(documents.url)
        let archive = Self.archive()
        try archive.dropLast(10).write(to: documents.url.appending(path: Self.archives[0]))
        // The record header and a group that claims more bytes than follow.
        var plugin = ESMFixture.tes4(recordCount: 1)
        plugin.append(Data("GRUP".utf8))
        plugin.append(contentsOf: [0xFF, 0, 0, 0])
        plugin.append(Data(count: 40))
        try plugin.write(to: documents.url.appending(path: "Skyrim.esm"))
        let files = try #require(CopiedGameFiles.find(in: documents.url))
        let problems = GameInstallCheck.run(copied: files).problems
        #expect(problems.map(\.kind) == [.incompleteFile, .incompleteFile])
        #expect(problems.map(\.subject) == [Self.archives[0], "Skyrim.esm"])
    }
}

struct CopyWatchTests {
    private static func grown(_ bytes: Int64, empty: Bool = false) -> CopyProgress {
        CopyProgress(bytes: bytes, hasEmptyFiles: empty)
    }

    @Test func anEmptyFileKeepsTheCopyRunningForMinutes() {
        var watch = CopyWatch()
        for _ in 1 ..< 90 {
            #expect(watch.observe(Self.grown(10, empty: true)) == .copying(bytes: 10))
        }
        #expect(watch.observe(Self.grown(10, empty: true)) == .settled(bytes: 10))
    }

    @Test func filesAlreadyThereSettleAtTheSecondLook() {
        var watch = CopyWatch()
        #expect(watch.observe(Self.grown(10)) == .copying(bytes: 10))
        #expect(watch.observe(Self.grown(10)) == .settled(bytes: 10))
    }

    @Test func aGrowingCopyNeedsALongerPause() {
        var watch = CopyWatch()
        _ = watch.observe(Self.grown(10))
        #expect(watch.observe(Self.grown(20)) == .copying(bytes: 20))
        #expect(watch.observe(Self.grown(20)) == .copying(bytes: 20))
        #expect(watch.observe(Self.grown(20)) == .copying(bytes: 20))
        #expect(watch.observe(Self.grown(20)) == .settled(bytes: 20))
        #expect(watch.observe(Self.grown(30)) == .copying(bytes: 30))
    }

    @Test func removedFilesStartOver() {
        var watch = CopyWatch()
        _ = watch.observe(Self.grown(10))
        #expect(watch.observe(nil) == .waiting)
        #expect(watch.observe(Self.grown(10)) == .copying(bytes: 10))
    }

    @Test func theShortfallCountsWhatIsAlreadyCopied() {
        let full = CopiedGameFiles.expectedBytes
        #expect(CopyWatch.shortfall(copied: 0, free: full) == nil)
        #expect(CopyWatch.shortfall(copied: 0, free: full - 5) == 5)
        #expect(CopyWatch.shortfall(copied: full, free: 0) == nil)
    }
}
