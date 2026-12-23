// How a fighter's scored entries fill its slots, with the examples of
// docs/skyrim/combat/equipment.md.

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import Testing

struct CombatEquipmentChoiceTests {
    private static let swordItem = CombatEquipmentItem.weapon(FormID(0x1001))
    private static let magicka = CombatEquipmentResource.magicka

    private static func melee(
        _ id: UInt32, score: Float, slots: CombatEquipmentSlots = .rightHand, reach: Float = 141
    ) -> CombatEquipmentEntry {
        var entry = CombatEquipmentEntry(
            item: .weapon(FormID(id)), slots: slots, itemClass: .attack, score: score, order: id
        )
        entry.range = .melee(reach: reach)
        entry.copies = 1
        entry.blocksAlone = true
        return entry
    }

    private static func bow(_ id: UInt32, score: Float) -> CombatEquipmentEntry {
        var entry = CombatEquipmentEntry(
            item: .weapon(FormID(id)), slots: .bothHands, itemClass: .attack, score: score,
            order: id
        )
        entry.range = .ranged(minimum: 256, maximum: 3686)
        entry.copies = 1
        return entry
    }

    /// Firebolt, which has an entry for each hand.
    private static func spell(
        _ id: UInt32, score: Float, cost: Float = 41, heldIn: CombatEquipmentSlots = []
    ) -> [CombatEquipmentEntry] {
        var entry = CombatEquipmentEntry(
            item: .spell(.plugin(name: "test.esm", objectID: id)), slots: .bothHands,
            itemClass: .attack, score: score, order: id
        )
        entry.range = .ranged(minimum: 256, maximum: 4096)
        entry.cost = CombatEquipmentCost(resource: magicka, amount: cost)
        return CombatEquipmentEntry.eitherHand(entry, isMelee: false, heldIn: heldIn)
    }

    private static func other(
        _ item: CombatEquipmentItem, _ itemClass: CombatEquipmentClass, score: Float,
        slots: CombatEquipmentSlots = .leftHand
    ) -> CombatEquipmentEntry {
        CombatEquipmentEntry(item: item, slots: slots, itemClass: itemClass, score: score)
    }

    private static func situation(
        _ distance: Float, targetRange: Float = 141
    ) -> CombatEquipmentSituation {
        CombatEquipmentSituation(
            distance: distance, distanceSoon: distance, radii: 40, targetRange: targetRange
        )
    }

    private static func budget(_ amount: Float) -> CombatEquipmentChoice.Budgets {
        [magicka: CombatEquipmentBudget(amount: amount)]
    }

    private static func held(_ entry: CombatEquipmentEntry) -> CombatEquipmentEntry {
        var held = entry
        held.isEquipped = true
        return held
    }

    /// The bandit of the page: an iron sword in hand and a hunting bow in the pack.
    @Test func aBanditKeepsItsSwordCloseAndDrawsItsBowFarOut() {
        let sword = Self.held(Self.melee(0x1001, score: 7))
        let bow = Self.bow(0x1002, score: 2.625)
        let near = Self.situation(150)
        #expect(abs(CombatEquipmentChoice.score(of: sword, in: near) - 7.1) < 0.001)
        #expect(abs(CombatEquipmentChoice.score(of: bow, in: near) - 0.2625) < 0.001)
        #expect(CombatEquipmentChoice.useNow([sword, bow], situation: near, budgets: [:])
            .map(\.item) == [sword.item])
        let far = Self.situation(2000)
        let expected: Float = 7 * 0.1 * 437 / 2000 + 0.1
        #expect(abs(CombatEquipmentChoice.score(of: sword, in: far) - expected) < 0.001)
        #expect(CombatEquipmentChoice.useNow([sword, bow], situation: far, budgets: [:])
            .map(\.item) == [bow.item])
        #expect(CombatEquipmentChoice.ideal([sword, bow], budgets: [:]).map(\.item)
            == [sword.item])
    }

    @Test func aHeldWeaponReachesFurtherAndAnUnreachableTargetCountsAsFar() {
        let sword = Self.melee(0x1001, score: 7)
        #expect(CombatEquipmentChoice.score(of: Self.held(sword), in: Self.situation(800)) == 7.1)
        #expect(CombatEquipmentChoice.score(of: sword, in: Self.situation(800)) < 1)
        var cutOff = Self.situation(150)
        cutOff.unreachable = 1000
        #expect(CombatEquipmentChoice.score(of: sword, in: cutOff) == 7 * 0.1)
        let shield = Self.other(.shield(FormID(3)), .protection, score: 3)
        #expect(CombatEquipmentChoice.score(of: shield, in: Self.situation(9000)) == 3)
    }

    /// Out of reach takes the smaller of both distances, and too close the larger.
    @Test func theDistanceASecondAheadAlsoCounts() {
        let sword = Self.held(Self.melee(0x1001, score: 7))
        let bow = Self.bow(0x1002, score: 2.625)
        var closing = Self.situation(2000)
        closing.distanceSoon = 300
        #expect(CombatEquipmentChoice.score(of: sword, in: closing) == 7.1)
        #expect(CombatEquipmentChoice.score(of: bow, in: closing) == 2.625)
        #expect(closing.isNear)
        #expect(closing.distanceLimit == 0)
        #expect(Self.situation(2000).distanceLimit == 141 + 40 + 512)
        #expect(Self.situation(600, targetRange: 0).distanceLimit == 512)
    }

    @Test func twoCopiesOfASwordFillBothHandsAndOneCopyDoesNot() {
        var pair = Self.melee(0x1001, score: 7, slots: .bothHands)
        pair.copies = 2
        let split = CombatEquipmentEntry.eitherHand(pair, isMelee: true, heldIn: .rightHand)
        let near = Self.situation(100)
        let both = CombatEquipmentChoice.useNow(split, situation: near, budgets: [:])
        #expect(both.map(\.slots) == [.rightHand, .leftHand])
        pair.copies = 1
        let single = CombatEquipmentEntry.eitherHand(pair, isMelee: true, heldIn: [])
        #expect(CombatEquipmentChoice.useNow(single, situation: near, budgets: [:])
            .map(\.slots) == [.rightHand])
    }

    @Test func aShieldTakesTheLeftHandBeforeASecondWeaponAndABowLeavesNoRoom() {
        let sword = Self.melee(0x1001, score: 7)
        let second = Self.melee(0x1002, score: 6, slots: .leftHand)
        let shield = Self.other(.shield(FormID(3)), .protection, score: 0.5)
        let near = Self.situation(100)
        #expect(CombatEquipmentChoice.useNow(
            [second, shield, sword], situation: near, budgets: [:]
        ).map(\.item) == [sword.item, shield.item])
        #expect(CombatEquipmentChoice.useNow(
            [Self.bow(0x1004, score: 90), shield, sword], situation: near, budgets: [:]
        ).map(\.item) == [.weapon(FormID(0x1004))])
    }

    @Test func theEmptyHandBlockNeedsAMeleeWeaponInTheRightHand() {
        let block = Self.other(.emptyHandBlock, .emptyHandBlock, score: 1)
        let near = Self.situation(100)
        let sword = Self.melee(0x1001, score: 7)
        #expect(CombatEquipmentChoice.useNow([block, sword], situation: near, budgets: [:])
            .map(\.item) == [sword.item, .emptyHandBlock])
        var dagger = sword
        dagger.blocksAlone = false
        #expect(CombatEquipmentChoice.useNow([block, dagger], situation: near, budgets: [:])
            .map(\.item) == [sword.item])
    }

    @Test func aMageHoldsOneSpellInBothHandsWhenItCanPayTwice() {
        let bolt = Self.spell(0x2001, score: 57.5)
        let sword = Self.melee(0x1001, score: 7)
        let far = Self.situation(2000)
        let rich = CombatEquipmentChoice.useNow(
            bolt + [sword], situation: far, budgets: Self.budget(100)
        )
        #expect(rich.map(\.slots) == [.leftHand, .rightHand])
        #expect(Set(rich.map(\.item)).count == 1)
        let poor = CombatEquipmentChoice.useNow(
            bolt + [sword], situation: far, budgets: Self.budget(50)
        )
        #expect(poor.map(\.item) == [bolt[0].item, sword.item])
        #expect(CombatEquipmentChoice.ideal(bolt + [sword], budgets: Self.budget(50))
            .first?.item == sword.item)
    }

    @Test func closeInTheSwordAndTheSpellShareTheHands() {
        let bolt = Self.spell(0x2001, score: 57.5)
        let chosen = CombatEquipmentChoice.useNow(
            bolt + [Self.melee(0x1001, score: 7)], situation: Self.situation(200),
            budgets: Self.budget(100)
        )
        #expect(chosen.map(\.slots) == [.rightHand, .leftHand])
        #expect(chosen.map(\.item) == [Self.swordItem, bolt[0].item])
    }

    @Test func aSpellThatCostsTooMuchIsTakenOnlyWhenNothingElseUsesTheMagicka() {
        let dear = Self.spell(0x2001, score: 50, cost: 200)
        let far = Self.situation(2000)
        #expect(CombatEquipmentChoice.useNow(dear, situation: far, budgets: Self.budget(10))
            .map(\.item) == [dear[0].item])
        let cheap = Self.spell(0x2002, score: 5, cost: 8)
        #expect(CombatEquipmentChoice.useNow(
            dear + cheap, situation: far, budgets: Self.budget(10)
        ).map(\.item) == [cheap[0].item])
        let regenerating = [Self.magicka: CombatEquipmentBudget(amount: 0, regeneration: 70)]
        #expect(CombatEquipmentChoice.useNow(
            dear, situation: far, budgets: regenerating
        ).count == 2)
    }

    @Test func aWeaponThatReachesTooLittleWaitsForAFreeHand() {
        let bolt = Self.spell(0x2001, score: 57.5).filter { $0.slots == .rightHand }
        let left = Self.melee(0x1001, score: 9, slots: .leftHand)
        let block = Self.other(.shield(FormID(3)), .protection, score: 0.5)
        let far = Self.situation(2000)
        let withShield = CombatEquipmentChoice.useNow(
            bolt + [left, block], situation: far, budgets: Self.budget(100)
        )
        #expect(withShield.map(\.item) == [bolt[0].item, block.item])
        let without = CombatEquipmentChoice.useNow(
            bolt + [left], situation: far, budgets: Self.budget(100)
        )
        #expect(without.map(\.item) == [bolt[0].item, left.item])
    }

    @Test func theHigherFormIDWinsATieAndAZeroScoreIsNeverTaken() {
        let first = Self.melee(0x1001, score: 7)
        let second = Self.melee(0x1002, score: 7)
        let near = Self.situation(100)
        #expect(CombatEquipmentChoice.useNow([first, second], situation: near, budgets: [:])
            .map(\.item) == [second.item])
        #expect(CombatEquipmentChoice.useNow(
            [Self.melee(0x1003, score: 0)], situation: near, budgets: [:]
        ).isEmpty)
    }

    @Test func thePassesTakeAPotionAndALongEffectBeforeTheAttack() {
        let potion = Self.other(.potion(FormID(5)), .restore, score: 25, slots: .potion)
        let ward = Self.other(
            .spell(.plugin(name: "a", objectID: 1)), .longWard, score: 1
        )
        let sword = Self.melee(0x1001, score: 7)
        let chosen = CombatEquipmentChoice.useNow(
            [sword, ward, potion], situation: Self.situation(100), budgets: [:]
        )
        #expect(chosen.map(\.item) == [potion.item, ward.item, sword.item])
    }
}
