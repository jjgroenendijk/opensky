// Build-queue-confined decoded collision cache. Keys match MeshLibrary's
// canonical mesh keys, so one streaming eviction drop-set releases render +
// collision caches without a second residency graph.

import Foundation
public import OpenSkyAssetCache
public import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
public import OpenSkyGameData

nonisolated public enum NIFCollisionLibraryError: Error, Equatable {
    case fileNotFound(path: String)
    case parseFailed(path: String, reason: String)
}

nonisolated public final class NIFCollisionLibrary {
    private let fileSystem: any GameFileSource
    private var cache: [String: NIFCollisionModel] = [:]
    private var touchedKeys: Set<String> = []
    /// Converted collision models, read before the NIF when current.
    public var assetCache: AssetCacheReader?
    /// Off reads and parses every model serially on the build thread.
    public var decodesInParallel = true
    /// Models `predecode(paths:)` made for the current build; a load takes its entry.
    private var predecoded: [String: NIFCollisionModel] = [:]

    public init(fileSystem: any GameFileSource) {
        self.fileSystem = fileSystem
    }

    /// The bodies an arrow or a bolt has left, cached apart from the whole model.
    public func model(path: String, ammunition: AmmunitionLook) throws -> NIFCollisionModel {
        let file = try meshKey(for: path)
        touchedKeys.insert(file)
        let key = Self.variantKey(file, ammunition)
        if let cached = cache[key] {
            return cached
        }
        guard let data = attempt({ try fileSystem.contents(forPath: file) }) else {
            throw NIFCollisionLibraryError.fileNotFound(path: file)
        }
        do {
            var nif = try NIFFile(data: data)
            nif.ammunition = ammunition
            let model = nif.collisionModel()
            cache[key] = model
            return model
        } catch {
            throw NIFCollisionLibraryError.parseFailed(
                path: file, reason: String(describing: error)
            )
        }
    }

    /// The key of the file a model came from, for the key of a whole model or of a part.
    public static func fileKey(of key: String) -> String {
        String(key.prefix { $0 != "|" })
    }

    private static func variantKey(_ key: String, _ ammunition: AmmunitionLook) -> String {
        key + "|" + ammunition.cacheKey
    }

    public func model(path: String) throws -> NIFCollisionModel {
        let key = try meshKey(for: path)
        touchedKeys.insert(key)
        if let cached = cache[key] {
            return cached
        }
        if let ready = predecoded.removeValue(forKey: key) {
            cache[key] = ready
            return ready
        }
        if let converted = assetCache?.value(forPath: key, decoder: .collision) {
            cache[key] = converted
            return converted
        }
        let data: Data
        do {
            data = try fileSystem.contents(forPath: key)
        } catch {
            throw NIFCollisionLibraryError.fileNotFound(path: key)
        }
        do {
            let model = try NIFFile(data: data).collisionModel()
            cache[key] = model
            return model
        } catch {
            throw NIFCollisionLibraryError.parseFailed(
                path: key,
                reason: String(describing: error)
            )
        }
    }

    /// Reads and parses the models of `paths` that are not loaded yet on every core
    /// (docs/opensky/decisions/concurrency.md). A failure is left to the serial load, which throws
    /// it.
    public func predecode(paths: some Sequence<String>) {
        guard decodesInParallel else { return }
        let keys = Set(paths.compactMap { element in attempt { try meshKey(for: element) } })
            .filter { cache[$0] == nil && predecoded[$0] == nil }
        guard keys.count >= ParallelDecode.minimumParallelItems else { return }
        let (cacheReader, files) = (assetCache, fileSystem.untimed)
        predecoded = ParallelDecode.map(keys) { key -> NIFCollisionModel? in
            if let converted = cacheReader?.value(forPath: key, decoder: .collision) {
                return converted
            }
            return attempt { try files.contents(forPath: key) }
                .flatMap { element in attempt { try NIFFile(data: element).collisionModel() } }
        }
    }

    /// Frees decodes no load asked for.
    public func dropPredecoded() {
        predecoded.removeAll()
    }

    public func drainTouchedKeys() -> Set<String> {
        let result = touchedKeys
        touchedKeys.removeAll(keepingCapacity: true)
        return result
    }

    @discardableResult
    public func evict(dropping keys: Set<String>) -> Int {
        let before = cache.count
        cache = cache.filter { key, _ in
            !keys.contains(Self.fileKey(of: key))
        }
        return before - cache.count
    }

    var loadedCount: Int {
        cache.count
    }

    public func canonicalKey(for path: String, ammunition: AmmunitionLook? = nil) -> String {
        let key = attempt { try meshKey(for: path) } ?? path
        return ammunition.map { Self.variantKey(key, $0) } ?? key
    }

    private func meshKey(for path: String) throws -> String {
        guard let normalized = attempt({ try VirtualFileSystem.normalize(path) }) else {
            throw NIFCollisionLibraryError.fileNotFound(path: path)
        }
        return normalized.hasPrefix("meshes\\") ? normalized : "meshes\\" + normalized
    }
}
