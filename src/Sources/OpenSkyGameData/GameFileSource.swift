// The read side of the game data root. `VirtualFileSystem` is the real source;
// a test passes an in-memory one instead of writing files to disk.

public import Foundation
public import OpenSkyFormatsCore

/// Resolves resource paths to bytes. Paths are case- and separator-insensitive,
/// as in `VirtualFileSystem.normalize(_:)` (docs/skyrim/formats/vfs.md).
nonisolated public protocol GameFileSource: Sendable {
    func exists(_ path: String) -> Bool
    func contents(forPath path: String) throws -> Data
    /// Every archive-provided path, sorted by path.
    func archiveEntries() -> [VFSEntry]
    /// Canonical keys of files directly inside `directory`, sorted.
    func fileNames(inDirectory directory: String) -> [String]
    /// Which file provides `path` and its state, so a cache can tell when it changed.
    func provenance(forPath path: String) -> GameFileProvenance?
    /// The same files without load phase timing, for reads on decode workers. The phase
    /// recorder keeps one stack of open phases, so only the build thread may time a read.
    var untimed: any GameFileSource { get }
    /// The archive file a resource ID names (docs/skyrim/formats/bsa.md#resource-ids); nil when
    /// no archive holds it. Loose files never match.
    func archivePath(for id: ArchiveResourceID) -> String?
    /// Builds the index `archivePath(for:)` reads, if it is not built yet.
    func buildResourceIndexIfNeeded()
    /// Asks the disk to read `path` into the page cache and returns at once.
    func warmUp(path: String)
}

/// The file that provides one resource: an archive, or `loose` for a file under `Data/`.
nonisolated public struct GameFileProvenance: Equatable, Sendable {
    public static let looseOrigin = "loose"

    public let origin: String
    /// The resource's own size in bytes, as stored.
    public let size: UInt64
    /// Modification time of the providing file, in whole seconds since 1970.
    public let modified: Int64

    public init(origin: String, size: UInt64, modified: Int64) {
        self.origin = origin
        self.size = size
        self.modified = modified
    }
}

nonisolated extension GameFileSource {
    public func provenance(forPath _: String) -> GameFileProvenance? {
        nil
    }

    public var untimed: any GameFileSource {
        self
    }

    public func archivePath(for _: ArchiveResourceID) -> String? {
        nil
    }

    public func buildResourceIndexIfNeeded() {}

    public func warmUp(path _: String) {}
}

/// A file source that changes how files are read but takes every listing and lookup
/// from `base`.
nonisolated public protocol WrappingFileSource: GameFileSource {
    var base: any GameFileSource { get }
}

nonisolated extension WrappingFileSource {
    public func archiveEntries() -> [VFSEntry] {
        base.archiveEntries()
    }

    public func fileNames(inDirectory directory: String) -> [String] {
        base.fileNames(inDirectory: directory)
    }

    public func provenance(forPath path: String) -> GameFileProvenance? {
        base.provenance(forPath: path)
    }

    public func archivePath(for id: ArchiveResourceID) -> String? {
        base.archivePath(for: id)
    }

    public func buildResourceIndexIfNeeded() {
        base.buildResourceIndexIfNeeded()
    }

    public func warmUp(path: String) {
        base.warmUp(path: path)
    }
}
