// The equip icon of a readied scroll and of a two-handed weapon
// (docs/skyrim/ui/inventory-menu.md#list-data).

import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMenus
import Testing

struct InventoryMenuHandsTests {
    private static let scroll = FormID(0x20)
    private static let greatsword = FormID(0x21)
    private static let sword = FormID(0x22)

    private static func row(_ item: FormID, worn: HandSlots = []) -> InventoryMenuEntry {
        var row = InventoryMenuEntry(
            item: item, name: "Item \(item.rawValue)", count: 1, weight: 1, value: 1,
            isEquipped: !worn.isEmpty, family: nil
        )
        row.hands = worn
        return row
    }

    @Test func aTwoHandedWeaponHoldsBothHands() {
        var model = InventoryMenuModel(
            allEntries: [
                Self.row(Self.greatsword, worn: .rightHand), Self.row(Self.sword, worn: .rightHand)
            ],
            categories: [], carriedWeight: 0, gold: 0
        )
        model.markHands(scrolls: []) { $0 == Self.greatsword }
        #expect(model.allEntries.map(\.hands) == [.bothHands, .rightHand])
    }

    @Test func aReadiedScrollMarksOneRowWithoutAHand() {
        var model = InventoryMenuModel(
            allEntries: [Self.row(Self.scroll), Self.row(Self.scroll), Self.row(Self.sword)],
            categories: [], carriedWeight: 0, gold: 0
        )
        model.markHands(scrolls: [Self.scroll]) { _ in false }
        #expect(model.allEntries.map(\.isEquipped) == [true, false, false])
        #expect(model.allEntries.map(\.hands) == [[], [], []])
    }
}
