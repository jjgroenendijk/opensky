// `AddItem` and `RemoveItem` for every argument a script can pass: a base form, a leveled
// item, a form list, and a placed reference.
// Rules: docs/skyrim/items/inventory-state.md, "Script item natives".

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface

extension InventoryCoordinator.ScriptItems {
    /// `ObjectReference.AddItem`. Gives the stacks that went in, or nil for a holder or a
    /// source that cannot work.
    public func scriptAdd(
        _ source: ScriptItemSource, count: Int32, to key: ReferenceKey
    ) -> [InventoryStack]? {
        guard let runtime = coordinator.runtime, let holder = scriptHolder(key) else { return nil }
        switch source {
        case let .reference(reference):
            guard let added = attempt({ try runtime.addReference(reference, to: holder) })
            else { return nil }
            return added
        case let .list(items):
            guard count > 0 else { return [] }
            return items.filter(runtime.isCarryable).compactMap {
                scriptAddItem($0, count: count, to: key)
                    ? InventoryStack(item: $0, count: count) : nil
            }
        case let .form(item) where runtime.inventory.baselines.isLeveled(item):
            guard count > 0 else { return nil }
            return attempt { try runtime.addLeveledItem(item, count: count, to: holder) }
        case let .form(item):
            return scriptAddItem(item, count: count, to: key)
                ? [InventoryStack(item: item, count: count)] : nil
        }
    }

    /// `ObjectReference.RemoveItem`. Gives the stacks that left, or nil for a holder or a
    /// source that cannot work, such as a leveled item on an actor.
    public func scriptRemove(
        _ source: ScriptItemSource, count: Int32, from key: ReferenceKey, to other: ReferenceKey?
    ) -> InventoryResult<[InventoryStack]?> {
        guard
            let runtime = coordinator.runtime, let holder = scriptHolder(key)
        else { return InventoryResult(nil) }
        let wanted: [InventoryStack]
        switch source {
        case let .reference(reference):
            let destination = other.flatMap(scriptHolder)
            let worn = runtime.inventory.inventory(of: holder).equipped
            let moved = attempt {
                try runtime.moveReference(reference, from: holder, to: destination)
            }
            guard let moved, !moved.isEmpty else { return InventoryResult(moved) }
            let dressed = coordinator.gearRoutine.itemsMoved(
                moved.map(\.item), from: holder, to: destination, wornBefore: worn,
                removedByScript: true
            )
            return InventoryResult(moved, commands: equipmentChanges(holder, dressed))
        case let .list(items):
            wanted = items.filter(runtime.isCarryable)
                .map { InventoryStack(item: $0, count: count) }
        case let .form(item) where runtime.inventory.baselines.isLeveled(item):
            guard case .container = holder.owner else { return InventoryResult(nil) }
            wanted = runtime.leveledStacks(of: item, count: count, in: holder)
        case let .form(item):
            wanted = [InventoryStack(item: item, count: count)]
        }
        let inventory = runtime.inventory
        var commands: [InventoryCommand] = []
        let moved = wanted.compactMap { stack -> InventoryStack? in
            let before = inventory.count(of: stack.item, in: holder)
            let result = scriptRemoveItem(stack.item, count: stack.count, from: key, to: other)
            commands += result.commands.filter { !commands.contains($0) }
            let left = before - inventory.count(of: stack.item, in: holder)
            return left > 0 ? InventoryStack(item: stack.item, count: left) : nil
        }
        return InventoryResult(moved, commands: commands)
    }
}
