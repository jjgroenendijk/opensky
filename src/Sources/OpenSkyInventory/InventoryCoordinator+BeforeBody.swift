// What an actor holds and wears before its 3D is first built
// (docs/skyrim/scripting/condition-functions-unloaded.md#items).

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension InventoryCoordinator.ScriptItems {
    /// An actor that no cell load built yet, with the inventory its records give. It wears
    /// nothing.
    func isBeforeBody(_ holder: InventoryHolder) -> Bool {
        guard case .actor = holder.owner, let runtime = coordinator.runtime else { return false }
        return scriptHolder(holder.key) == nil && !coordinator.world.hadBody(holder.key)
            && runtime.store.component(ReferenceInventoryState.self, for: holder.key) == nil
    }

    /// The stacks of `holder`, without an outfit that only comes with its 3D.
    func heldStacks(of holder: InventoryHolder) -> [InventoryStack] {
        guard let inventory = coordinator.runtime?.inventory else { return [] }
        if
            case let .actor(base) = holder.owner, isBeforeBody(holder),
            let plain = inventory.baselines.plainItems(
                ofActor: base, roll: inventory.roll(of: holder)
            )
        {
            return plain
        }
        return inventory.inventory(of: holder).stacks
    }

    func heldCount(of item: FormID, in holder: InventoryHolder) -> Int32 {
        guard isBeforeBody(holder) else {
            return coordinator.runtime?.inventory.count(of: item, in: holder) ?? 0
        }
        return heldStacks(of: holder).filter { $0.item == item }.reduce(0) { $0 + $1.count }
    }
}
