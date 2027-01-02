// The files the app makes again when they are gone, such as compiled pipelines. They lie in
// the system's caches folder: no backup holds them, and iOS may empty it at any time.

public import Foundation
import OpenSkyFormatsCore

nonisolated public struct AppCaches: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// The folder that holds every cache of the app.
    public static func standard() throws -> Self {
        try Self(folder: AssetCacheLocation.defaultFolder().deletingLastPathComponent())
    }

    /// The space the caches take on disk.
    public func bytes(fileManager: FileManager = .default) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard
            let files = fileManager.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
        else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            let values = attemptIfPresent { try file.resourceValues(forKeys: keys) }
            guard values?.isRegularFile == true else { continue }
            total += Int64(values?.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    /// Deletes the caches. Only call it while no game runs.
    public func clear(fileManager: FileManager = .default) throws {
        guard fileManager.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        for entry in try fileManager.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil
        ) {
            try fileManager.removeItem(at: entry)
        }
    }
}
