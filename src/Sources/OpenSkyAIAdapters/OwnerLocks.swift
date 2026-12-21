// The teleport doors a script or a package step locked or unlocked as the owner: they open or
// close their owned cells to the player and end an active lock list
// (docs/skyrim/world/locks.md#cell-lock-lists).

import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
struct OwnerLocks {
    let hosts: any AIWorldHosts

    /// Marks the owned interiors that the doors changed since the last call and their linked
    /// doors stand in, and answers them.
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
                let destination = door.teleportDestination
            else { continue }
            let cells = [door.formID, destination.door]
                .compactMap(lookup.interiorCell(holding:))
                .filter { hasOwner($0, lookup: lookup, bridge: bridge) }
            touched.formUnion(cells)
            for key in cells.compactMap(bridge.referenceKey(forFormID:)) {
                bridge.updateScriptedState(of: key) {
                    $0.setFlag(ScriptedStateName.openedByOwner, lock.isLocked ? nil : true)
                }
            }
        }
        return touched
    }

    /// A script's owner counts first; it can also take the owner away.
    private func hasOwner(
        _ cell: FormID, lookup: PlacedRecordLookup, bridge: any PapyrusWorldStateBridgePort
    ) -> Bool {
        if
            let key = bridge.referenceKey(forFormID: cell),
            let scripted = hosts.crime.scriptedOwner?(key)
        {
            return scripted != nil
        }
        return lookup.hasOwner(interiorCell: cell)
    }
}
