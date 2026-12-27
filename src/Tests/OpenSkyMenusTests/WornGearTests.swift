// The bar's damage and the bracketed differences, by the worn weapons, ammunition, and
// armour.

import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMenus
import Testing

struct WornGearTests {
    private static let sword = WornGear.Held(damage: 10, kind: .oneHandSword)
    private static let bow = WornGear.Held(damage: 9, kind: .bow)
    private static let arrow = WornGear.Held(damage: 8, kind: .bow)

    private static func gear(
        right: WornGear.Held?, left: WornGear.Held? = nil, ammunition: WornGear.Held? = nil
    ) -> WornGear {
        var gear = WornGear()
        gear.right = right
        gear.left = left
        gear.ammunition = ammunition
        return gear
    }

    @Test func theBarCountsAmmunitionOnlyWithABow() {
        #expect(Self.gear(right: Self.sword, left: Self.sword, ammunition: Self.arrow).damage == 20)
        #expect(Self.gear(right: Self.bow, ammunition: Self.arrow).damage == 17)
        #expect(Self.gear(right: nil, ammunition: Self.arrow).damage == 0)
    }

    /// The example of the Skyrim page: two worn swords of 10.
    @Test func aWeaponReplacesBothHands() {
        let gear = Self.gear(right: Self.sword, left: Self.sword)
        #expect(gear.change(toWeapon: .init(damage: 12, kind: .oneHandSword)) == -8)
        #expect(gear.change(toWeapon: Self.sword) == -10)
    }

    @Test func theAmmunitionMovesWithTheKindOfWeapon() {
        let archer = Self.gear(right: Self.bow, ammunition: Self.arrow)
        #expect(archer.change(toWeapon: Self.sword) == 10 - 9 - 8)
        #expect(archer.change(toWeapon: .init(damage: 11, kind: .bow)) == 2)
        let fighter = Self.gear(right: Self.sword, ammunition: Self.arrow)
        #expect(fighter.change(toWeapon: Self.bow) == 9 - 10 + 8)
        #expect(fighter.change(toWeapon: .init(damage: 12, kind: .oneHandAxe)) == 2)
        #expect(Self.gear(right: nil, ammunition: Self.arrow).change(toWeapon: Self.bow) == 9)
    }

    @Test func ammunitionComparesOnlyWithItsOwnKindOfWeapon() {
        let archer = Self.gear(right: Self.bow, ammunition: Self.arrow)
        #expect(archer.change(toAmmunition: .init(damage: 12, kind: .bow)) == 4)
        #expect(archer.change(toAmmunition: .init(damage: 12, kind: .crossbow)) == nil)
        #expect(Self.gear(right: Self.sword).change(toAmmunition: Self.arrow) == nil)
    }

    private static func items() throws -> ItemDefinitionStore {
        let weapon = { (formID: UInt32, animation: UInt8, damage: UInt16) in
            ESMFixture.record("WEAP", formID: formID, data: ESMFixture.field(
                "DATA", InventoryFixture.weaponData(value: 25, weight: 9, damage: damage)
            ) + ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
                animation: animation, speed: 1, reach: 1, flags: 0
            )))
        }
        let armour = { (formID: UInt32, slots: UInt32, rating: UInt32) in
            ESMFixture.record("ARMO", formID: formID, data: ESMFixture.field(
                "BOD2", ESMFixture.words([slots, 1])
            ) + ESMFixture.field(
                "DATA", InventoryFixture.valueWeightData(value: 25, weight: 5)
            ) + ESMFixture.field("DNAM", ESMFixture.words([rating])))
        }
        let arrow = ESMFixture.record("AMMO", formID: 0x40, data: ESMFixture.field(
            "DATA", InventoryFixture.ammoData(
                projectile: 0, flags: 4, damage: 8, value: 1, weight: 0
            )
        ))
        return try ItemDefinitionStore(file: ESMFixture.plugin(records: [
            weapon(0x10, 1, 7), weapon(0x11, 5, 15), armour(0x30, 1 << 7, 500),
            armour(0x31, 1 << 2, 2000), armour(0x32, 1 << 2 | 1 << 7, 3000), arrow
        ]))
    }

    private static func row(
        _ item: UInt32, worn: Bool = false, hands: HandSlots = []
    ) -> InventoryMenuEntry {
        var row = InventoryMenuEntry(
            item: FormID(item), name: "", count: 1, weight: 1, value: 1, isEquipped: worn,
            family: nil
        )
        row.hands = hands
        return row
    }

    @Test func wornRowsFillTheHandsAndTheArmour() throws {
        let numbers = try #require(try GearNumbers(items: Self.items(), stats: .base))
        let swords = WornGear(
            rows: [
                Self.row(0x10, worn: true, hands: [.rightHand, .leftHand]), Self.row(0x11),
                Self.row(0x40, worn: true)
            ], numbers: numbers
        )
        #expect(swords.damage == 14)
        #expect(swords.ammunition == Self.arrow)
        let greatsword = WornGear(
            rows: [Self.row(0x11, worn: true, hands: [.rightHand, .leftHand])],
            numbers: numbers
        )
        #expect(greatsword.damage == 15)
        #expect(greatsword.left == nil)
    }

    @Test func armourComparesWithEachPieceItReplaces() throws {
        let numbers = try #require(try GearNumbers(items: Self.items(), stats: .base))
        let worn = WornGear(
            rows: [Self.row(0x30, worn: true), Self.row(0x31, worn: true)],
            numbers: numbers
        )
        let card = InventoryItemCard(name: "", kind: "", value: 1, weight: 1)
        let compare = { (item: UInt32, isWorn: Bool) in
            worn.comparing(card, row: Self.row(item), isWorn: isWorn, numbers: numbers)
        }
        #expect(compare(0x32, false).armourChange == 30 - 5 - 20)
        #expect(compare(0x31, true).armourChange == 0)
        #expect(compare(0x31, false).armourChange == 0, "a container's copy of the same piece")
        #expect(compare(0x10, false).damageChange == 7)
        #expect(compare(0x40, false).damageChange == nil)
        #expect(compare(0x99, false) == card)
    }

    @Test func onlyThePlayersOwnWornPieceShowsNoDifference() throws {
        let numbers = try #require(try GearNumbers(items: Self.items(), stats: .base))
        var bar = ItemMenuBar()
        bar.gear = WornGear(rows: [Self.row(0x30, worn: true)], numbers: numbers)
        let card = InventoryItemCard(name: "", kind: "", value: 1, weight: 1)
        let worn = Self.row(0x31, worn: true)
        #expect(bar.comparing(card, with: worn, numbers: numbers)?.armourChange == 0)
        #expect(bar.comparing(card, with: worn, isOwn: false, numbers: numbers)?.armourChange == 20)
        #expect(bar.comparing(card, with: nil, numbers: numbers) == card)
        #expect(bar.comparing(nil, with: worn, numbers: numbers) == nil)
        #expect(GearNumbers(items: nil, stats: .base) == nil)
    }
}
