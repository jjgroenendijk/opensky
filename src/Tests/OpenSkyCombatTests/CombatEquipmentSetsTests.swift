// The score and range of a set, and the archer that walks in for its better sword.
// Rules: docs/skyrim/combat/equipment-movement.md.

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import Testing

struct CombatEquipmentSetsTests {
    private static func attack(
        _ id: UInt32, score: Float, range: CombatEquipmentRange,
        slots: CombatEquipmentSlots = .rightHand
    ) -> CombatEquipmentEntry {
        var entry = CombatEquipmentEntry(
            item: .weapon(FormID(id)), slots: slots, itemClass: .attack, score: score
        )
        entry.range = range
        return entry
    }

    private static let sword = attack(1, score: 7, range: .melee(reach: 141))
    private static let bow = attack(
        2, score: 2.625, range: .ranged(minimum: 256, maximum: 3686), slots: .bothHands
    )

    private static func style(offense: Float, defense: Float) -> CombatStyleTuning {
        CombatStyleTuning(
            offensiveMultiplier: offense, defensiveMultiplier: defense,
            meleeScoreMultiplier: 1, magicScoreMultiplier: 1
        )
    }

    private static func measure(
        _ taken: [CombatEquipmentEntry], limit: Float = 0
    ) -> CombatEquipmentSetMeasure {
        CombatEquipmentSetMeasure(of: taken, in: [sword, bow], distanceLimit: limit)
    }

    @Test func aSetCountsPlainScoresAndTheShortestRange() {
        var held = Self.sword
        held.score = 7.1
        let shield = CombatEquipmentEntry(
            item: .shield(FormID(3)), slots: .leftHand, itemClass: .protection, score: 3
        )
        let single = Self.measure([held, shield])
        #expect(single.score == 7)
        #expect(single.maximum == 141)
        #expect(single.best == 105.75)
        let both = Self.measure([Self.bow, held])
        #expect(both.score == 9.625)
        #expect(both.maximum == 141)
        #expect(Self.measure([held], limit: 693) == CombatEquipmentSetMeasure())
    }

    @Test func theBetterScoreItNeedsDependsOnTheStyle() {
        #expect(CombatEquipmentSets.scoreFactor(Self.style(offense: 1, defense: 0)) == 1.5)
        #expect(CombatEquipmentSets.scoreFactor(Self.style(offense: 0.5, defense: 0.5)) == 2)
        #expect(CombatEquipmentSets.scoreFactor(Self.style(offense: 0, defense: 1)) == 10)
        #expect(CombatEquipmentSets.scoreFactor(Self.style(offense: 0, defense: 0.5)) == 6)
    }

    /// The bandit of the page, with a bow in hand and a sword in its pack.
    @Test func anArcherWithABetterSwordWalksIn() {
        let sets = CombatEquipmentSets(
            ideal: Self.measure([Self.sword]), useNow: Self.measure([Self.bow]),
            radii: 40, targetRange: 141
        )
        func range(_ style: CombatStyleTuning, distance: Float) -> NPCArcheryRange {
            var range = NPCArcheryRange(style: style, radius: 20)
            range.follow(sets, distance: distance, distanceSoon: distance, style: style)
            return range
        }
        let middle = range(Self.style(offense: 0.5, defense: 0.5), distance: 2000)
        #expect(middle.preferred == 145.75)
        #expect(middle.farthest == 145.75)
        #expect(middle.minimum == 0)
        let defensive = Self.style(offense: 0, defense: 1)
        #expect(range(defensive, distance: 2000).preferred == 1556)
        #expect(range(defensive, distance: 2000).minimum == 0)
        #expect(range(defensive, distance: 600).preferred == 145.75)
    }

    @Test func aLongerIdealSetChangesNothing() {
        let sets = CombatEquipmentSets(
            ideal: Self.measure([Self.bow]), useNow: Self.measure([Self.sword]),
            radii: 40, targetRange: 141
        )
        let style = Self.style(offense: 0.5, defense: 0.5)
        #expect(sets.moving(distance: 100, distanceSoon: 100, style: style) == sets.useNow)
        var range = NPCArcheryRange(style: style, radius: 20)
        range.follow(sets, distance: 100, distanceSoon: 100, style: style)
        #expect(range == NPCArcheryRange(style: style, radius: 20))
    }
}
