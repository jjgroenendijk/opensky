// `AddItem` and `RemoveItem`, whose first argument is a base form, a leveled item, a form
// list, or a placed reference. See docs/skyrim/items/inventory-state.md#script-item-natives.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface

extension PapyrusNativeFunctions.InventoryNatives {
    private static let logger = EngineLogger(
        subsystem: Bundle.main.bundleIdentifier ?? "OpenSky",
        category: "PapyrusInventory"
    )

    /// `abSilent` (argument 2) hides the notice of both.
    static func installAddRemoveItem(
        on script: String, into registry: inout PapyrusNativeRegistry
    ) {
        withHolder(script, "AddItem", into: &registry) { call, world, bridge, holder in
            guard let source = itemSource(call, in: world) else {
                return failure(call, "AddItem needs an item")
            }
            let count = integer(call, at: 1) ?? 1
            let add = { bridge.addItem(source, count: count, to: holder) }
            // A reference exists already; anything else is made here.
            let added = if case .reference = source {
                add()
            } else {
                world.inventoryEvents.makingItems(add)
            }
            guard let added else {
                return failure(call, "AddItem could not add the item")
            }
            if !boolean(call, at: 2, default: false) {
                for stack in added {
                    world.itemNoticeLines.postItemNotice(
                        stack.item, count: stack.count, to: holder, word: \.added
                    )
                }
            }
            return .returned(.none)
        }
        withHolder(script, "RemoveItem", into: &registry) { call, world, bridge, holder in
            guard let source = itemSource(call, in: world) else {
                return failure(call, "RemoveItem needs an item")
            }
            let count = integer(call, at: 1) ?? 1
            let other = objectArgument(call, at: 3).flatMap { world.referenceKey(for: $0) }
            guard
                let removed = bridge.removeItem(source, count: count, from: holder, to: other)
            else { return failure(call, "RemoveItem could not remove the item") }
            if !boolean(call, at: 2, default: false) {
                for stack in removed {
                    world.itemNoticeLines.postItemNotice(
                        stack.item, count: stack.count, to: holder, word: \.removed
                    )
                }
            }
            return .returned(.none)
        }
    }

    /// What argument 0 names. Nil for `None` or a form no loaded plugin has.
    private static func itemSource(
        _ call: PapyrusNativeCall, in world: PapyrusWorldStateBridge
    ) -> ScriptItemSource? {
        guard let key = objectArgument(call, at: 0).flatMap(world.referenceKey(for:)) else {
            return nil
        }
        if world.isPlacedReference(key) {
            if let count = integer(call, at: 1), count != 1 {
                logger.warning(
                    "\(call.functionName, privacy: .public) of a reference takes a count of 1"
                )
            }
            return .reference(key)
        }
        if world.formLists.pluginFormListEntries(of: key) != nil {
            let entries = world.formListEntries(of: key) ?? []
            return .list(entries.compactMap { $0.flatMap(world.localFormID(of:)) })
        }
        return world.localFormID(of: key).map(ScriptItemSource.form)
    }
}

extension PapyrusWorldStateBridge {
    /// Whether `key` is an object in the world, or was one that went into an inventory. A
    /// form made in play has no reference behind it.
    func isPlacedReference(_ key: ReferenceKey) -> Bool {
        if case .generated = key {
            return true
        }
        return ports.references?.referenceEntry(key: key) != nil
            || ports.references?.pluginPlacement(of: key) != nil
    }
}
