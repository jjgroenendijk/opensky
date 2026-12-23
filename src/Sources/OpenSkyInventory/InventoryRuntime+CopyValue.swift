// What one copy of an item is worth: the record's value with its own enchantment, the
// worth of a made enchantment on the copy, and its temper. See docs/skyrim/items/barter.md
// and docs/skyrim/items/enchanting.md.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyWorldState

extension InventoryRuntime {
    /// `copy`'s gold value: the record's value with the temper, and then the enchantments.
    /// Zero when no loaded plugin describes `item`, or when the record's value is zero.
    public func value(of item: FormID, copy: ItemCopy) -> Int32 {
        let items = baselines.items
        guard let definition = items.definition(item), definition.value > 0 else { return 0 }
        var added = Int64(items.gameValue(of: item)) - Int64(definition.value)
        if let id = copy.enchantment, let made = madeEnchantment(id) {
            added += Int64(made.addedValue(
                isWeapon: definition.family == .weapon, settings: items.enchantedValueSettings
            ))
        }
        let tempered = (Float(definition.value) * Tempering.valueMultiplier(level: copy.level))
            .rounded(.down)
        return Int32(clamping: Int64(min(tempered, Float(Int32.max))) + added)
    }

    /// The best held copy's value, which is the copy an item card shows.
    public func bestCopyValue(of item: FormID, in holder: InventoryHolder) -> Int32 {
        value(of: item, copy: copies(of: item, in: holder).first ?? .plain)
    }

    /// The player made every made enchantment, so the player's component holds it.
    private func madeEnchantment(_ id: FormID) -> MadeEnchantment? {
        store.component(EnchantingState.self, for: ReferenceKey.player)?.made[id]
    }
}
