// The doors a script locked or unlocked as the owner: they open or close their cells to the
// player and end an active lock list (docs/skyrim/world/locks.md#cell-lock-lists).

import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
struct OwnerLocks {
    let hosts: any AIWorldHosts

    /// Marks the cells of the doors changed since the last call, and answers the interiors
    /// those doors and their linked doors stand in.
    func take() -> Set<FormID> {
        guard let bridge = hosts.scripts.bridge, let lookup = hosts.streamer.placedRecords else {
            return []
        }
        let locks = bridge.gameNatives.ownerLocks
        guard !locks.isEmpty else { return [] }
        bridge.gameNatives.ownerLocks = []
        var touched: Set<FormID> = []
        for lock in locks {
            guard
                let door = lookup.entry(for: lock.reference)?.placedReference,
                door.teleportDestination != nil || isPlainDoor(door.formID)
            else { continue }
            let cells = [door.formID, door.teleportDestination?.door].compactMap(\.self)
                .compactMap(lookup.interiorCell(holding:))
            touched.formUnion(cells)
            guard door.teleportDestination != nil else { continue }
            for key in cells.compactMap(bridge.referenceKey(forFormID:)) {
                bridge.updateScriptedState(of: key) {
                    $0.setFlag(ScriptedStateName.openedByOwner, lock.isLocked ? nil : true)
                }
            }
        }
        return touched
    }

    private func isPlainDoor(_ door: FormID) -> Bool {
        hosts.streamer.residentInteraction(reference: door)?.action == .open
    }
}
