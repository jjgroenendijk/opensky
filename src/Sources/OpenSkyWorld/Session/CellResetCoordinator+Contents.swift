// The contents of one container after Papyrus `Reset`. See docs/skyrim/physics/traps.md#reset.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
public import OpenSkyWorldState

extension CellResetCoordinator {
    /// Gives a container what its record holds again, and deletes what the container itself
    /// dropped. Any other object keeps its state.
    public func resetContents(of entry: RuntimeReferenceEntry) {
        guard queries.isContainer(entry) else { return }
        let inventory = queries.inventoryWithQuestItem(entry)
        let cell = store.delta(for: entry.key)?.cell
        store.endLeveledRoll(of: entry.key)
        if let inventory {
            store.set(inventory, for: entry.key, in: cell)
        } else {
            store.reset(.inventory, for: entry.key)
            store.reset(.itemCopies, for: entry.key)
        }
        for key in store.sortedDirtyKeys() {
            guard
                let spawn = store.component(ReferenceSpawnState.self, for: key),
                spawn.dropper == entry.key, !queries.isQuestItem(spawn.base)
            else { continue }
            store.set(ReferenceDeletionState.deleted, for: key, in: spawn.location)
        }
    }
}
