// Which carried weapon an NPC equips beside its outfit, with the ammunition for a bow.

import OpenSkyFormatsESM
@testable import OpenSkyGameData
import Testing

struct CarriedEquipmentTests {
    private static let sword = FormID(0x10)
    private static let greatsword = FormID(0x11)
    private static let bow = FormID(0x12)
    private static let fists = FormID(0x13)
    private static let shield = FormID(0x20)
    private static let ironArrow = FormID(0x40)
    private static let steelArrow = FormID(0x41)
    private static let bolt = FormID(0x42)

    private static let catalog = EquipmentCatalog(items: [
        sword.rawValue: weapon(.rightHand, .oneHandSword, damage: 8),
        greatsword.rawValue: weapon(.bothHands, .twoHandSword, damage: 17),
        bow.rawValue: weapon(.bothHands, .bow, damage: 20),
        fists.rawValue: weapon(.rightHand, .other, damage: 30),
        shield.rawValue: EquippableItem(
            occupancy: EquipmentOccupancy(slots: BodySlots(rawValue: 1 << 9), hands: .leftHand),
            modelPath: nil, rating: 20
        ),
        ironArrow.rawValue: ammunition(firedBy: .bow, damage: 8),
        steelArrow.rawValue: ammunition(firedBy: .bow, damage: 10),
        bolt.rawValue: ammunition(firedBy: .crossbow, damage: 18)
    ])

    @Test func theStrongestMeleeWeaponWinsOverABow() {
        let picks = Self.catalog.weaponPicks(
            worn: [], carried: [Self.bow, Self.sword, Self.greatsword, Self.fists]
        )
        #expect(picks == [Self.greatsword])
    }

    /// An archer's style multiplies a bow's damage past the melee weapons'.
    @Test func aMissileStyleHoldsTheBow() {
        let archer = WeaponPreference(melee: 0.83, ranged: 3.2)
        let warrior = WeaponPreference(melee: 1, ranged: 0.3)
        let carried = [Self.sword, Self.bow, Self.steelArrow]
        #expect(Self.catalog.weaponPicks(worn: [], carried: carried, preference: archer)
            == [Self.bow, Self.steelArrow])
        #expect(Self.catalog.weaponPicks(worn: [], carried: carried, preference: warrior)
            == [Self.sword])
    }

    /// A player-only weapon is never picked, nor one not used in normal combat.
    @Test func theSecondFlagsWordKeepsAWeaponFromAnNPC() {
        var playerOnly = Self.weapon(.bothHands, .twoHandSword, damage: 40)
        playerOnly.weaponFlags = [.playerOnly]
        var ceremonial = Self.weapon(.bothHands, .twoHandAxe, damage: 30)
        ceremonial.weaponFlags = [.notUsedInNormalCombat]
        var items = Self.catalog.items
        items[0x50] = playerOnly
        items[0x51] = ceremonial
        let catalog = EquipmentCatalog(items: items)
        let carried = [FormID(0x50), FormID(0x51), Self.sword]
        let warrior = WeaponPreference(melee: 1, ranged: 0.3)
        #expect(catalog.weaponPicks(worn: [], carried: carried) == [Self.sword])
        #expect(catalog.weaponPicks(worn: [], carried: carried, preference: warrior)
            == [Self.sword])
        #expect(catalog.weaponPicks(worn: [], carried: [FormID(0x50), FormID(0x51)]).isEmpty)
    }

    /// `fCombatBoundWeaponDPSBonus` puts a weak bound weapon ahead of a strong sword, but
    /// flag `0x40` still scores it 0 first.
    @Test func anNPCPrefersABoundWeaponItCarries() {
        var bound = Self.weapon(.bothHands, .twoHandSword, damage: 1)
        bound.weaponFlags = [.boundWeapon]
        var ceremonialBound = bound
        ceremonialBound.weaponFlags = [.boundWeapon, .notUsedInNormalCombat]
        var items = Self.catalog.items
        items[0x52] = bound
        items[0x53] = ceremonialBound
        let catalog = EquipmentCatalog(items: items)
        let warrior = WeaponPreference(melee: 1, ranged: 0.3)
        #expect(catalog.weaponPicks(
            worn: [], carried: [Self.sword, FormID(0x52)], preference: warrior
        ) == [FormID(0x52)])
        #expect(catalog.weaponPicks(
            worn: [], carried: [Self.sword, FormID(0x53)], preference: warrior
        ) == [Self.sword])
    }

    /// Every kind of ammunition scores the same, so the better arrow does not win.
    @Test func aBowIsHeldWithItsFirstArrows() {
        let picks = Self.catalog.weaponPicks(
            worn: [], carried: [Self.bolt, Self.ironArrow, Self.bow, Self.steelArrow]
        )
        #expect(picks == [Self.bow, Self.ironArrow])
    }

    @Test func arrowsStayInTheBagWithoutABow() {
        let picks = Self.catalog.weaponPicks(worn: [], carried: [Self.sword, Self.steelArrow])
        #expect(picks == [Self.sword])
    }

    /// A staff and fists are not in the list of types.
    @Test func aStaffIsNeverPicked() {
        var items = Self.catalog.items
        items[0x60] = Self.weapon(.rightHand, .staff, damage: 90)
        let catalog = EquipmentCatalog(items: items)
        #expect(catalog.weaponPicks(worn: [], carried: [FormID(0x60), Self.fists]).isEmpty)
    }

    /// Equal scores: the axe takes the greatsword's place, and otherwise the lower type wins.
    @Test func aTieBetweenTypesGoesToTheLowerTypeButToTheAxe() {
        let catalog = EquipmentCatalog(items: [
            1: Self.weapon(.bothHands, .twoHandSword, damage: 10),
            2: Self.weapon(.bothHands, .twoHandAxe, damage: 10),
            3: Self.weapon(.rightHand, .oneHandDagger, damage: 10),
            4: Self.weapon(.rightHand, .oneHandSword, damage: 10),
            5: Self.weapon(.bothHands, .twoHandSword, damage: 11)
        ])
        let picks = { (carried: [UInt32]) in
            catalog.weaponPicks(worn: [], carried: carried.map { FormID($0) })
        }
        #expect(picks([1, 2]) == [FormID(2)])
        #expect(picks([5, 2]) == [FormID(5)])
        #expect(picks([3, 4]) == [FormID(4)])
    }

    /// The gold value breaks a tie of the actor's own weapons; a given one must be better.
    @Test func theGoldValueBreaksATieOfItsOwnWeaponsOnly() {
        var dear = Self.weapon(.rightHand, .oneHandSword, damage: 8)
        dear.goldValue = 100
        var items = Self.catalog.items
        items[0x61] = dear
        let catalog = EquipmentCatalog(items: items)
        #expect(catalog.weaponPicks(worn: [], carried: [Self.sword, FormID(0x61)])
            == [FormID(0x61)])
        var gift = HeldGear(FormID(0x61))
        gift.isGiven = true
        #expect(catalog.weaponPicks(worn: [], held: [gift, HeldGear(Self.sword)]) == [Self.sword])
        gift.skillFactor = 1.1
        #expect(catalog.weaponPicks(worn: [], held: [gift, HeldGear(Self.sword)])
            == [FormID(0x61)])
    }

    @Test func aWornShieldLeavesRoomForAOneHandedWeaponOnly() {
        let picks = Self.catalog.weaponPicks(
            worn: [Self.shield], carried: [Self.greatsword, Self.sword]
        )
        let twoHandedOnly = Self.catalog.weaponPicks(
            worn: [Self.shield], carried: [Self.greatsword]
        )
        #expect(picks == [Self.sword])
        #expect(twoHandedOnly.isEmpty)
    }

    private static func weapon(
        _ hands: HandSlots, _ type: Weapon.AnimationType, damage: Float
    ) -> EquippableItem {
        EquippableItem(
            occupancy: EquipmentOccupancy(hands: hands),
            modelPath: "weapon.nif", animationType: type, rating: damage
        )
    }

    private static func ammunition(
        firedBy type: Weapon.AnimationType, damage: Float
    ) -> EquippableItem {
        EquippableItem(
            occupancy: EquipmentOccupancy(ammunition: true),
            modelPath: "arrow.nif", animationType: type, rating: damage
        )
    }
}

extension EquipmentCatalog {
    fileprivate func weaponPicks(
        worn: [FormID], carried: [FormID], preference: WeaponPreference? = nil
    ) -> [FormID] {
        weaponPicks(worn: worn, held: carried.map(HeldGear.init), preference: preference)
    }
}
