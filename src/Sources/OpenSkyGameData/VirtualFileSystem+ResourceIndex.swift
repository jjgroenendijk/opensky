// Archive files by resource ID, and the read hints of the cell warm-up
// (docs/skyrim/formats/bsa.md#resource-ids, docs/skyrim/world/cell-streaming.md#warm-up).

import Foundation
public import OpenSkyFormatsCore
import Synchronization

nonisolated extension VirtualFileSystem {
    public func archivePath(for id: ArchiveResourceID) -> String? {
        buildResourceIndexIfNeeded()
        guard
            let location = resourceIndex.withLock({ $0?[id] }),
            let archive = openedArchive(at: location.slot)
        else { return nil }
        return archive.entries[location.entry].path
    }

    public func buildResourceIndexIfNeeded() {
        resourceIndex.withLock { index in
            guard index == nil else { return }
            let slots = Array(0 ..< archiveCount)
            let ids = ParallelDecode.map(slots) { slot in openedArchive(at: slot)?.resourceIDs() }
            var built: [ArchiveResourceID: (slot: Int, entry: Int)] = [:]
            // Lowest priority first, so a higher-priority archive overwrites.
            for slot in slots.reversed() {
                for (entry, id) in (ids[slot] ?? []).enumerated() {
                    built[id] = (slot, entry)
                }
            }
            index = built
        }
    }

    /// A loose file wins over the archives, as in `contents(forPath:)`.
    public func warmUp(path: String) {
        guard let normalized = attempt({ try Self.normalize(path) }) else { return }
        if let url = looseFileURL(for: normalized) {
            FileReadAhead.start(url, when: .textureWarmup)
        } else if let (archive, entry) = archiveEntry(for: normalized) {
            archive.adviseRead(of: entry, when: .textureWarmup)
        }
    }
}
