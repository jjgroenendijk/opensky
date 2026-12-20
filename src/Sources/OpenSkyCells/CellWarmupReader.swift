// Sends the read hints of a cell warm-up on a queue of its own. A hint waits for its
// read when the pages are not in memory, so the build thread must never send one
// (docs/skyrim/world/cell-streaming.md#warm-up).

import Foundation
public import OpenSkyAssetCache
import OpenSkyFormatsCore
public import OpenSkyGameData

nonisolated public final class CellWarmupReader: Sendable {
    /// Several hints at once keep the disk busy.
    private static let lanes = 4
    private let queue = DispatchQueue(
        label: "nl.jjgroenendijk.opensky.cell-warmup", qos: .userInitiated
    )

    public init() {}

    /// Returns at once. A file with a cache entry reads the entry instead.
    public func read(
        _ plan: CellWarmupPlan,
        files: any GameFileSource,
        meshCache: AssetCacheReader?,
        textureCache: AssetCacheReader?
    ) {
        let requests = plan.meshes.map { ($0, AssetCacheKind.mesh, meshCache) }
            + plan.textures.map { ($0, AssetCacheKind.texture, textureCache) }
        guard !requests.isEmpty else { return }
        queue.async {
            let lanes = min(Self.lanes, requests.count)
            DispatchQueue.concurrentPerform(iterations: lanes) { lane in
                for index in stride(from: lane, to: requests.count, by: lanes) {
                    let (path, kind, cache) = requests[index]
                    Self.read(path, kind: kind, cache: cache, files: files)
                }
            }
        }
    }

    /// Blocks until every hint sent so far has gone out. Never call it on the reader's queue.
    func waitUntilIdle() {
        queue.sync {}
    }

    private static func read(
        _ path: String, kind: AssetCacheKind, cache: AssetCacheReader?, files: any GameFileSource
    ) {
        if
            let entry = cache?.entryURL(forPath: path, kind: kind),
            FileReadAhead.start(entry, when: .textureWarmup)
        {
            return
        }
        files.warmUp(path: path)
    }
}
