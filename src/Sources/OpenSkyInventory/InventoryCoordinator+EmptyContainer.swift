// Whether the crosshair says that a container or a corpse is empty.
// See docs/skyrim/ui/hud.md#an-empty-container.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension InventoryCoordinator.ContainerTrade {
    /// Whether `interaction` holds nothing that the player could see. An untouched
    /// container answers from its record, because the prompt rolls no levelled list.
    func showsEmpty(_ interaction: PlacedInteraction) -> Bool {
        guard interaction.action == .search, let runtime = coordinator.runtime else {
            return false
        }
        if interaction.isCorpse {
            guard
                let entry = runtime.references?.referenceEntry(formID: interaction.reference),
                !hasDroppedWeapon(entry.key, in: runtime)
            else { return false }
            return !holdsShownItem(
                runtime.actorHolder(entry: entry, base: interaction.base), in: runtime
            )
        }
        guard let holder = containerHolder(for: interaction) else { return false }
        if runtime.inventory.hasRuntimeInventory(holder) {
            return !holdsShownItem(holder, in: runtime)
        }
        let items = runtime.inventory.baselines.items
        guard let record = items.containers[interaction.base.rawValue] else { return false }
        return !record.entries.contains { $0.count >= 1 }
    }

    private func holdsShownItem(_ holder: InventoryHolder, in runtime: WorldItemRuntime) -> Bool {
        let items = runtime.inventory.baselines.items
        return runtime.inventory.inventory(of: holder).stacks.contains { stack in
            guard stack.count >= 1, let item = items.definition(stack.item) else { return false }
            return item.isPlayable && item.name != nil
        }
    }

    /// The weapon that fell from a dead hand still counts as the body's while it lies there.
    private func hasDroppedWeapon(_ body: ReferenceKey, in runtime: WorldItemRuntime) -> Bool {
        guard let weapon = coordinator.droppedWeapons[body] else { return false }
        return runtime.references?.referenceEntry(key: weapon) != nil
    }
}
