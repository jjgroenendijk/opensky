import OpenSkyFormatsESM
import OpenSkyInventoryInterface
@testable import OpenSkyMenus
import Testing

struct ShownGearStatsTests {
    /// A card takes the player's shown value over the base; an item with none keeps it.
    @Test func shownValuesReplaceTheBase() {
        let cards: [FormID: InventoryItemCard] = [
            FormID(0x10): InventoryItemCard(
                layout: .weapon, name: "Iron Sword", kind: "Weapon", value: 25, weight: 9,
                damage: 7
            ),
            FormID(0x20): InventoryItemCard(
                layout: .armour, name: "Hide Helmet", kind: "Light", value: 20, weight: 2,
                armourRating: 10
            )
        ]
        let stats = ShownGearStats(
            damage: { item, level in item == FormID(0x10) ? 9 + Int(level) : nil },
            armour: { _, _ in nil },
            armourBonus: 40
        )
        var sword = InventoryMenuEntry(
            item: FormID(0x10), name: "Fine Iron Sword", count: 1, weight: 9, value: 30,
            isEquipped: true, family: nil
        )
        sword.copy = ItemCopy(level: 1)
        let helmet = InventoryMenuEntry(
            item: FormID(0x20), name: "", count: 1, weight: 2, value: 20,
            isEquipped: true, family: nil
        )

        let card = InventoryMenuMovieBridge.card(for: sword, stats: stats) { cards[$0] }
        let worn = InventoryMenuMovieBridge.card(for: helmet, stats: stats) { cards[$0] }

        #expect(card?.damage == 10)
        #expect(worn?.armourRating == 10)
        #expect(ShownGearStats.base.damage(FormID(0x10), 0) == nil)
    }
}
