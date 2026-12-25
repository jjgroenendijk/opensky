// A cell's lock list at work: its locks lock when it loads, and a listed actor that leaves
// locks the doors it owns again, with their linked doors
// (docs/skyrim/world/locks.md#cell-lock-lists).

import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
struct CellLockLists {
    let worldState: any WorldStateStorePort
    let streamer: any CellStreamerPort
    let bridge: (any PapyrusWorldStateBridgePort)?

    /// Locks every lock of an interior that loads with a lock list.
    func lockOnLoad(_ scene: some CellScenePort) {
        guard
            case let .interior(cell)? = scene.location,
            let lookup = streamer.placedRecords, !lookup.lockListActors(ofCell: cell).isEmpty
        else { return }
        for interaction in scene.interactions.values {
            guard let entry = scene.references.entry(for: interaction.reference) else { continue }
            lock(entry.key, baseline: interaction.lock, in: scene.location)
        }
    }

    /// `leaving` left the interior `cell`. `doors` are doors of that cell, and `staying` the
    /// bases of the actors still in it.
    func actorLeft(
        _ leaving: (actor: ReferenceKey, base: FormID), cell: FormID, doors: [ReferenceKey],
        staying: [FormID]
    ) {
        let (actor, base) = leaving
        guard let lookup = streamer.placedRecords else { return }
        let listed = lookup.lockListActors(ofCell: cell)
        guard CellLockListRule.relocks(leaving: base, listed: listed, staying: staying) else {
            return
        }
        for door in doors {
            guard
                let placed = lookup.entry(for: door)?.placedReference,
                CellLockListRule.owns(
                    owner: placed.owner, rank: placed.ownerFactionRank, base: base,
                    factionRank: { factionRank(of: actor, in: $0) }
                ),
                lock(door, baseline: placed.lock, in: .interior(cell)),
                let linked = placed.teleportDestination?.door
            else { continue }
            // The owner's lock closes the cell to visitors (`OwnerLocks`).
            bridge?.gameNatives.ownerLocks.append(
                PapyrusOwnerLock(reference: door, isLocked: true)
            )
            guard let key = bridge?.referenceKey(forFormID: linked) else { continue }
            lock(
                key, baseline: lookup.entry(for: key)?.placedReference?.lock,
                in: streamer.cellLocation(of: key)
            )
        }
    }

    /// Locks `key` at its level; false when it has no lock.
    @discardableResult
    private func lock(
        _ key: ReferenceKey,
        baseline: LockData?,
        in cell: CellSceneLocation?
    ) -> Bool {
        guard
            let state = ReferenceLockState.resolve(
                baseline: baseline, delta: worldState.component(ReferenceLockState.self, for: key)
            )
        else { return false }
        if let locked = CellLockListRule.locking(state) {
            worldState.set(locked, for: key, in: cell)
        }
        return true
    }

    /// Nil also below 0: a faction's door is open to its members only
    /// (docs/skyrim/formats/packages.md).
    private func factionRank(of actor: ReferenceKey, in owner: FormID) -> Int32? {
        guard
            let bridge, let faction = bridge.referenceKey(forFormID: owner),
            case let rank?? = bridge.factionRank(of: actor, in: faction), rank >= 0
        else { return nil }
        return Int32(rank)
    }
}
