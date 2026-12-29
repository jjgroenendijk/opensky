// The entries a fighter's carried items give, and how a chosen set changes its hands
// (docs/skyrim/combat/equipment.md).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import Testing

struct CombatEquipmentListTests {
    private static let sword = FormID(1)
    private static let bow = FormID(2)
    private static let shield = FormID(3)
    private static let torch = FormID(4)

    private static func weapon(
        _ item: FormID, _ hand: CombatHandType, isEquipped: Bool = false
    ) -> CombatCarriedWeapon {
        CombatCarriedWeapon(
            item: item,
            profile: MeleeWeaponProfile(damage: 7, reach: 1, speed: 1, handType: hand),
            flags: [], isEquipped: isEquipped
        )
    }

    private static func entries(
        _ facts: CombatEquipmentFacts, flees: Bool = false, shotRange: Float = 3686
    ) -> [CombatEquipmentEntry] {
        CombatEquipmentList.entries(
            of: facts, style: .neutral, flees: flees, measures: CombatEquipmentMeasures(
                reach: { _ in 141 }, shot: { _ in .ranged(minimum: 256, maximum: shotRange) }
            )
        )
    }

    @Test func skillAndBonusRaiseTheScoreAndALongShotDoublesABow() throws {
        var sword = Self.weapon(Self.sword, .sword)
        sword.skillMultiplier = 1.5
        sword.damageBonus = 2
        let facts = CombatEquipmentFacts(weapons: [sword, Self.weapon(Self.bow, .bow)])
        let far = Self.entries(facts)
        #expect(far.first { $0.item == .weapon(Self.sword) }?.score == 12.5)
        let long = try #require(far.first { $0.item == .weapon(Self.bow) })
        let short = try #require(Self.entries(facts, shotRange: 1000)
            .first { $0.item == .weapon(Self.bow) })
        #expect(abs(long.score - 2.8) < 0.001)
        #expect(abs(short.score - 1.4) < 0.001)
        #expect(long.slots == .bothHands)
    }

    @Test func aShieldAndATorchCountTheBlockSkill() throws {
        var facts = CombatEquipmentFacts(shields: [
            CombatCarriedShield(item: Self.shield, armourRating: 2000, isEquipped: false)
        ])
        facts.blockSkill = 15
        facts.heldTorch = Self.torch
        let made = Self.entries(facts)
        let shield = try #require(made.first { $0.item == .shield(Self.shield) })
        let torch = try #require(made.first { $0.item == .torch(Self.torch) })
        #expect(abs(shield.score - 3) < 0.001)
        #expect(abs(torch.score - 0.15) < 0.001)
        #expect(torch.isEquipped)
        let fleeing = Self.entries(facts, flees: true).map(\.item)
        #expect(fleeing == [.shield(Self.shield)])
    }

    /// A race with no melee type fights with its bare hands at full score and has no block.
    @Test func bareHandsKeepAFifthBesideMeleeWeapons() {
        var facts = CombatEquipmentFacts()
        facts.unarmed = Self.weapon(FormID(0x1F4), .handToHand)
        let human = Self.entries(facts)
        #expect(human.map(\.item) == [.unarmed, .emptyHandBlock])
        #expect(abs(human[0].score - 1.4) < 0.001)
        #expect(human[0].copies == nil)
        facts.allowsMelee = false
        let beast = Self.entries(facts)
        #expect(beast.map(\.item) == [.unarmed])
        #expect(beast[0].score == 7)
    }

    /// The race's own slot decides which hands the bare hands need.
    @Test func bareHandsTakeTheSlotsOfTheRace() {
        var facts = CombatEquipmentFacts()
        facts.unarmed = Self.weapon(FormID(0x1F4), .handToHand)
        func slots() -> [CombatEquipmentSlots] {
            Self.entries(facts).filter { $0.item == .unarmed }.map(\.slots)
        }
        #expect(slots() == [.bothHands])
        facts.unarmedSlots = CombatUnarmedSlots(.choice([.rightHand, .leftHand]))
        #expect(slots() == [.leftHand, .rightHand])
        facts.unarmedSlots = CombatUnarmedSlots(.fixed(.leftHand))
        #expect(slots() == [.leftHand])
        facts.unarmedSlots = CombatUnarmedSlots(.choice(.rightHand))
        #expect(slots() == [.rightHand])
    }

    @Test func aHandNothingWasChosenForKeepsItsItem() {
        let sword = Self.entries(CombatEquipmentFacts(weapons: [Self.weapon(Self.sword, .sword)]))
            .filter { $0.item == .weapon(Self.sword) }
        let withTorch = CombatHeldSet(right: FormID(9), left: Self.torch)
        #expect(CombatHeldSet(sword, over: withTorch)
            == CombatHeldSet(right: Self.sword, left: Self.torch))
        let block = CombatEquipmentEntry(
            item: .emptyHandBlock, slots: .leftHand, itemClass: .emptyHandBlock, score: 1
        )
        #expect(CombatHeldSet(sword + [block], over: withTorch)
            == CombatHeldSet(right: Self.sword))
        let archer = CombatHeldSet(right: Self.bow, left: Self.bow)
        #expect(CombatHeldSet(sword, over: archer) == CombatHeldSet(right: Self.sword))
        #expect(CombatHeldSet([], over: archer) == archer)
    }

    @Test func aDualWielderGetsAnEntryForEachHand() {
        var facts = CombatEquipmentFacts(weapons: [Self.weapon(Self.sword, .sword)])
        facts.dualWields = true
        let hands = Self.entries(facts).filter { $0.item == .weapon(Self.sword) }.map(\.slots)
        #expect(Set(hands) == [.leftHand, .rightHand])
    }

    @Test func theHeldSetReadsTheHandsOfTheFacts() {
        var facts = CombatEquipmentFacts(weapons: [
            Self.weapon(Self.sword, .sword, isEquipped: true)
        ])
        #expect(CombatHeldSet(held: facts) == CombatHeldSet(right: Self.sword))
        facts.heldTorch = Self.torch
        #expect(CombatHeldSet(held: facts) == CombatHeldSet(right: Self.sword, left: Self.torch))
        let archer = CombatEquipmentFacts(weapons: [Self.weapon(Self.bow, .bow, isEquipped: true)])
        #expect(CombatHeldSet(held: archer) == CombatHeldSet(right: Self.bow, left: Self.bow))
    }

    @Test func onlyAFreeHandChanges() {
        let held = CombatHeldSet(right: Self.sword)
        let chosen = CombatHeldSet(right: FormID(9), left: Self.shield)
        #expect(held.changing(.bothHands, to: chosen) == chosen)
        #expect(held.changing(.leftHand, to: chosen)
            == CombatHeldSet(right: Self.sword, left: Self.shield))
        #expect(held.changing(.rightHand, to: chosen) == CombatHeldSet(right: FormID(9)))
        let bow = CombatHeldSet(right: Self.bow, left: Self.bow)
        #expect(held.changing(.leftHand, to: bow) == held)
        #expect(bow.changedHands(from: held) == .bothHands)
        #expect(chosen.changedHands(from: held.changing(.rightHand, to: chosen)) == .leftHand)
    }

    /// Outside a fight only the best weapon is taken.
    @Test func takingAWeaponKeepsAShieldUnlessBothHandsAreNeeded() {
        let held = CombatHeldSet(left: Self.shield)
        #expect(held.taking(Self.weapon(Self.sword, .sword))
            == CombatHeldSet(right: Self.sword, left: Self.shield))
        let bow = held.taking(Self.weapon(Self.bow, .bow))
        #expect(bow == CombatHeldSet(right: Self.bow, left: Self.bow))
        #expect(bow.taking(Self.weapon(Self.sword, .sword)) == CombatHeldSet(right: Self.sword))
    }

    @Test func aShotFliesAsFarAsItsSpeedAndGravityAllow() {
        #expect(NPCArcheryRange.ballisticRange(speed: 100, gravity: 10) == 1000)
        #expect(NPCArcheryRange.ballisticRange(speed: 100, gravity: 0) == .infinity)
    }

    /// The bonus of a bound weapon stays out when a spell that makes one is compared.
    @Test func aBoundWeaponsPlainScoreLeavesItsBonusOut() {
        let bound = CombatCarriedWeapon(
            item: Self.sword,
            profile: MeleeWeaponProfile(damage: 7, reach: 1, speed: 1, handType: .sword),
            flags: .boundWeapon, isEquipped: false
        )
        let plain = CombatEquipmentList.plainScore(
            of: Self.weapon(Self.sword, .sword), style: .neutral
        )
        #expect(CombatEquipmentList.plainScore(of: bound, style: .neutral) == plain)
        #expect(CombatEquipmentList.score(of: bound, style: .neutral) > plain)
    }
}
