// The race's weapon types and hands, and dual wielding, in the carried weapon pick.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct RaceWeaponRuleTests {
    private static let sword = FormID(0x10)
    private static let dagger = FormID(0x11)
    private static let bow = FormID(0x12)
    private static let shield = FormID(0x20)

    private static let catalog = EquipmentCatalog(items: [
        sword.rawValue: weapon(.rightHand, .oneHandSword, damage: 7),
        dagger.rawValue: weapon(.rightHand, .oneHandDagger, damage: 4),
        bow.rawValue: weapon(.bothHands, .bow, damage: 7),
        shield.rawValue: EquippableItem(
            occupancy: EquipmentOccupancy(slots: BodySlots(rawValue: 1 << 9), hands: .leftHand),
            modelPath: nil, rating: 20
        )
    ])

    private static let dualWielder = RaceWeaponRule(
        equipmentTypes: nil, hands: nil, dualWields: true
    )

    private static func held(_ items: [FormID]) -> [HeldGear] {
        items.map(HeldGear.init)
    }

    @Test func aDualWielderHoldsTheSecondOneHandedWeaponLeft() {
        let picks = Self.catalog.weaponPicks(
            worn: [], held: Self.held([Self.dagger, Self.sword]), rule: Self.dualWielder
        )
        #expect(picks == [Self.sword, Self.dagger])
        let hands = WornWeapons.resolve(in: picks, leftHand: nil) {
            Self.catalog.item($0)?.occupancy.hands
        }
        #expect(hands == WornWeapons(right: Self.sword, left: Self.dagger))
    }

    @Test func withoutTheStyleFlagTheActorHoldsOneWeapon() {
        let picks = Self.catalog.weaponPicks(
            worn: [], held: Self.held([Self.dagger, Self.sword])
        )
        #expect(picks == [Self.sword])
    }

    @Test func aWornShieldKeepsTheLeftHand() {
        let picks = Self.catalog.weaponPicks(
            worn: [Self.shield], held: Self.held([Self.dagger, Self.sword]), rule: Self.dualWielder
        )
        #expect(picks == [Self.sword])
    }

    @Test func aMissingVNAMBitLeavesTheWeaponOut() {
        // Bit 7 is the bow; bit 1 the one-handed sword is missing.
        let archers = RaceWeaponRule(equipmentTypes: 1 << 7, hands: nil, dualWields: false)
        let picks = Self.catalog.weaponPicks(
            worn: [], held: Self.held([Self.sword, Self.bow]), rule: archers
        )
        #expect(picks == [Self.bow])
        #expect(RaceWeaponRule.equipmentBit(of: .crossbow) == 12)
        #expect(RaceWeaponRule.equipmentBit(of: .staff) == 8)
    }

    @Test func aRaceWithOnlyARightHandSlotHoldsNoTwoHandedWeapon() throws {
        let oneHand = RaceWeaponRule(equipmentTypes: nil, hands: .rightHand, dualWields: false)
        #expect(try !oneHand.allows(#require(Self.catalog.item(Self.bow))))
        #expect(try oneHand.allows(#require(Self.catalog.item(Self.sword))))
    }

    /// `DATA` with the dual-wield flag, and `VNAM` allowing swords and bows.
    @Test func readsTheRaceRecordAndTheStyleFlag() throws {
        var data = Data(count: 0x20)
        data.appendUInt32(0x4000_0000)
        data.append(Data(count: 128 - data.count))
        var vnam = Data()
        vnam.appendUInt32(1 << 1 | 1 << 7)
        let race = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x13746,
                data: ESMFixture.field("DATA", data) + ESMFixture.field("VNAM", vnam)
            )),
            localized: false
        )
        let rule = RaceWeaponRule(race: race, style: nil, slots: EquipSlotTable())
        #expect(rule.equipmentTypes == 1 << 1 | 1 << 7)
        #expect(rule.hands == nil)
        #expect(!rule.dualWields)
        #expect(try !rule.allows(#require(Self.catalog.item(Self.dagger))))
    }

    private static func weapon(
        _ hands: HandSlots, _ type: Weapon.AnimationType, damage: Float
    ) -> EquippableItem {
        EquippableItem(
            occupancy: EquipmentOccupancy(hands: hands),
            modelPath: "weapon.nif", animationType: type, rating: damage
        )
    }

    @Test func theUnarmedSlotMustPassTheRaceSlots() throws {
        func slot(_ id: UInt32, _ name: String, _ parents: [UInt32] = [], all: Bool = false) throws
            -> EquipSlot
        {
            try EquipSlot(record: ShoutFixture.record(
                type: "EQUP",
                fields: EquipSlotFixture.fields(
                    editorID: name,
                    parents: parents,
                    usesAllParents: all
                ),
                formID: id
            ))
        }
        let right: UInt32 = 0x100, left: UInt32 = 0x110, either: UInt32 = 0x120,
            both: UInt32 = 0x130
        let table = try EquipSlotTable(slots: [
            right: slot(right, "RightHand"), left: slot(left, "LeftHand"),
            either: slot(either, "EitherHand", [right, left]),
            both: slot(both, "BothHands", [right, left], all: true)
        ])
        let humanoid = [FormID(right), FormID(left)]
        #expect(RaceWeaponRule.unarmedSlotPasses(FormID(both), listed: humanoid, slots: table))
        #expect(!RaceWeaponRule.unarmedSlotPasses(
            FormID(both),
            listed: [FormID(right)],
            slots: table
        ))
        #expect(RaceWeaponRule.unarmedSlotPasses(
            FormID(either),
            listed: [FormID(right)],
            slots: table
        ))
        #expect(!RaceWeaponRule.unarmedSlotPasses(nil, listed: humanoid, slots: table))
        #expect(RaceWeaponRule.any.unarmed == .fixed([.rightHand, .leftHand]))
        #expect(RaceWeaponRule.unarmedHands(FormID(either), listed: humanoid, slots: table)
            == .choice([.rightHand, .leftHand]))
        #expect(RaceWeaponRule.unarmedHands(FormID(both), listed: [], slots: table) == nil)
    }

    /// The slot list may begin with a slot for both hands, which is neither hand's own.
    @Test func theSlotListSaysWhichHandIsFirst() throws {
        let right: UInt32 = 0x100, left: UInt32 = 0x110, both: UInt32 = 0x130
        func slot(_ id: UInt32, _ name: String, _ parents: [UInt32] = []) throws -> EquipSlot {
            try EquipSlot(record: ShoutFixture.record(
                type: "EQUP",
                fields: EquipSlotFixture.fields(
                    editorID: name, parents: parents, usesAllParents: true
                ),
                formID: id
            ))
        }
        let table = try EquipSlotTable(slots: [
            right: slot(right, "RightHand"), left: slot(left, "LeftHand"),
            both: slot(both, "BothHands", [right, left])
        ])
        func leftFirst(_ listed: [UInt32]) -> Bool {
            RaceWeaponRule.listsLeftFirst(listed.map { FormID($0) }, slots: table)
        }
        #expect(leftFirst([both, left, right]))
        #expect(leftFirst([left]))
        #expect(!leftFirst([both, right, left]))
        #expect(!leftFirst([both]))
        #expect(!leftFirst([]))
    }
}
