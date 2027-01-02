// The size and the deletion of the app's caches, in a folder the test makes.

import Foundation
@testable import OpenSkyAssetCache
import Testing

struct AppCachesTests {
    private let folder = FileManager.default.temporaryDirectory
        .appending(path: "AppCachesTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    @Test func theCachesAreMeasuredAndDeletedButTheFolderStays() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let inner = folder.appending(path: "AssetCache/pipelines", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 100_000).write(to: inner.appending(path: "a.mtl4archive"))
        let caches = AppCaches(folder: folder)
        #expect(caches.bytes() >= 100_000)
        try caches.clear()
        #expect(caches.bytes() == 0)
        #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    }

    @Test func aFolderIOSRemovedCountsAsEmpty() throws {
        let caches = AppCaches(folder: folder)
        #expect(caches.bytes() == 0)
        try caches.clear()
    }

    @Test func theStandardFolderLiesInTheSystemCaches() throws {
        let caches = try AppCaches.standard()
        #expect(caches.folder.deletingLastPathComponent().lastPathComponent == "Caches")
    }
}
