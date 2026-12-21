@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMenus
import Testing

struct HUDItemStatTests {
    private func card(damage: Int? = nil, rating: Float? = nil) -> InventoryItemCard {
        InventoryItemCard(
            layout: .weapon, name: "Iron Sword", kind: "", value: 25, weight: 9,
            damage: damage, armourRating: rating, effects: [], enchantment: nil,
            isStolen: false, hotkey: nil, isFavourite: false
        )
    }

    @Test func aWeaponShowsDamageAndArmourShowsItsRating() {
        let texts = GameSettingTexts<HUDItemStatText>.vanilla
        #expect(HUDItemStat.of(card(damage: 7), item: FormID(1), texts: texts) == HUDItemStat(
            value: 7,
            label: "DAMAGE"
        ))
        #expect(
            HUDItemStat.of(card(rating: 25), item: FormID(1), texts: texts)
                == HUDItemStat(value: 25, label: "ARMOR RATING")
        )
        #expect(HUDItemStat.of(card(), item: FormID(1), texts: texts) == nil)
        #expect(HUDItemStat.of(nil, item: FormID(1), texts: texts) == nil)
    }

    @Test func theStatShowsWhatThePlayerWouldGet() {
        let stats = ShownGearStats(
            damage: { item, _ in item == FormID(1) ? 12 : nil }, armour: { _, _ in 40 }
        )
        let texts = GameSettingTexts<HUDItemStatText>.vanilla
        let sword = HUDItemStat.of(card(damage: 7), item: FormID(1), stats: stats, texts: texts)
        let shield = HUDItemStat.of(card(rating: 25), item: FormID(2), stats: stats, texts: texts)
        #expect(sword?.value == 12)
        #expect(shield?.value == 40)
        let arrow = HUDItemStat.of(card(), item: FormID(1), stats: stats, texts: texts)
        #expect(arrow == HUDItemStat(value: 12, label: "DAMAGE"))
    }
}
