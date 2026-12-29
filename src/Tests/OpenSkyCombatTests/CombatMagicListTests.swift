// The entries of magic items, what pays for them, and the state of a fighter's casts
// (docs/skyrim/combat/magic-choice.md, docs/skyrim/combat/npc-casting.md).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import Testing

struct CombatMagicListTests {
    private typealias Fixture = CombatMagicFixture

    private static var style: CombatStyleTuning {
        var style = CombatStyleTuning.neutral
        style.magicScoreMultiplier = 2
        style.staffScoreMultiplier = 0.5
        style.shoutScoreMultiplier = 3
        return style
    }

    @Test func theStyleWeighsEachSourceAndALongRangeDoubles() {
        #expect(CombatMagicList.score(of: Fixture.spell(), style: Self.style) == 60)
        #expect(CombatMagicList.score(of: Fixture.staff(), style: Self.style) == 15)
        #expect(CombatMagicList.score(of: Fixture.shout(), style: Self.style) == 90)
        #expect(CombatMagicList.score(of: Fixture.potion(), style: Self.style) == 25)
        #expect(CombatMagicList.score(of: Fixture.bolt(), style: Self.style) == 120)
    }

    @Test func aSpellForEitherHandGetsTwoEntries() {
        var spell = Fixture.spell()
        spell.heldIn = .leftHand
        let entries = CombatMagicList.entries(of: spell, style: .neutral)
        #expect(entries.count == 2)
        #expect(Set(entries.map(\.slots.rawValue))
            == [CombatEquipmentSlots.leftHand.rawValue, CombatEquipmentSlots.rightHand.rawValue])
        #expect(entries.allSatisfy { $0.cost?.resource == .magicka })
        #expect(CombatMagicList.entries(of: Fixture.shout(), style: .neutral).map(\.slots)
            == [.voice])
    }

    /// The only copy of a staff pays from the hand that holds it.
    @Test func aHeldStaffPaysFromItsHand() {
        var staff = Fixture.staff()
        #expect(CombatMagicList.entries(of: staff, style: .neutral).allSatisfy { $0.cost == nil })
        staff.heldIn = .rightHand
        staff.copies = 1
        let entries = CombatMagicList.entries(of: staff, style: .neutral)
        #expect(entries.allSatisfy { $0.cost?.resource == .staffCharge(.rightHand) })
    }

    @Test func aSpellAboveTheGreatestMagickaIsNotListed() {
        var facts = CombatMagicFacts()
        facts.items = [Fixture.spell(), Fixture.staff()]
        facts.magicka = 5
        facts.magickaMaximum = 20
        facts.staffCharge = [.right: 100]
        func listed() -> Set<CombatEquipmentItem> {
            Set(CombatMagicList.entries(of: facts, style: .neutral) { _ in true }.map(\.item))
        }
        #expect(listed().count == 2)
        facts.magickaMaximum = 19
        #expect(listed() == [Fixture.staff().item])
        #expect(CombatMagicList.entries(of: facts, style: .neutral) { _ in false }.isEmpty)
        let budgets = CombatMagicList.budgets(of: facts)
        #expect(budgets.keys.contains(.magicka))
        #expect(budgets.keys.contains(.staffCharge(.rightHand)))
    }

    /// A held spell counts for its shortest cast: an attack 3 s, a ward 1.5 s.
    @Test func aHeldSpellBudgetsItsShortestCast() {
        #expect(Fixture.bolt(isHeld: true).budgetCost == 60)
        #expect(Fixture.bolt().budgetCost == 20)
        var ward = Fixture.spell(.ward)
        ward.isConcentration = true
        #expect(ward.budgetCost == 30)
    }

    // MARK: - A fighter's casts

    private static func holding(
        _ items: [CombatMagicItem], in hands: [SpellHand: ReferenceKey]
    ) -> (CombatFighterMagic, CombatHeldSet) {
        var magic = CombatFighterMagic()
        var set = CombatHeldSet()
        set.spells = hands
        _ = magic.take(items, holding: set)
        return (magic, set)
    }

    @Test func aNewItemInAHandBreaksItsCastOff() {
        let bolt = Fixture.bolt()
        let ward = Fixture.spell(.ward)
        var (magic, set) = Self.holding([bolt, ward], in: [.right: bolt.spell, .left: ward.spell])
        #expect(magic.castingHands == [.left, .right])
        #expect(magic.isWarding)
        #expect(magic.aimedAttack == bolt.spell)
        magic.update(.right) { $0.cast.began() }
        #expect(magic.isHandCasting)
        var broken = magic.take([bolt, ward], holding: set)
        #expect(broken.isEmpty)
        set.spells[.right] = nil
        broken = magic.take([bolt, ward], holding: set)
        #expect(broken == [.right])
        #expect(magic.castingHands == [.left])
        magic.empty(.left)
        #expect(magic.isEmpty)
    }

    @Test func aStaffIsHeldByItsInventoryItem() {
        let staff = Fixture.staff()
        let set = CombatHeldSet(right: FormID(0x70))
        #expect(set.holds(staff, in: .right))
        #expect(!set.holds(staff, in: .left))
    }

    @Test func onlyACastUnderWayRaisesItsCorpse() {
        var raise = Fixture.spell(.reanimate)
        raise.corpse = .generated(99)
        var (magic, _) = Self.holding([raise], in: [.right: raise.spell])
        #expect(magic.corpse == nil)
        magic.update(.right) { $0.cast.began() }
        #expect(magic.corpse == .generated(99))
        magic.resetHands()
        #expect(magic.corpse == nil)
    }

    @Test func aUsedKindPauses() {
        var magic = CombatFighterMagic()
        magic.noteUse(of: Fixture.spell(.summon))
        var script = Fixture.spell(.script)
        script.scriptDelay = 2
        magic.noteUse(of: script)
        magic.noteUse(of: Fixture.spell(.restoreHealth))
        #expect(magic.pauses == [.summon: 30, .script: 2])
        magic.advance(by: 2)
        #expect(magic.pauses == [.summon: 28])
    }

    /// The potion gives 40 points a drink, so the second one passes a cap of 75.
    @Test func aRestorePausesOnceItGaveBackEnough() {
        var magic = CombatFighterMagic()
        var potion = Fixture.potion()
        potion.restores = 40
        magic.select(shout: nil, potion: potion)
        magic.noteRestored(potion, in: .potion, cap: 75)
        #expect(magic.pauses.isEmpty)
        magic.noteRestored(potion, in: .potion, cap: 75)
        #expect(magic.pauses == Self.healthPause)
        magic.advance(by: 15)
        magic.noteRestored(potion, in: .potion, cap: 75)
        #expect(magic.pauses.isEmpty)
    }

    /// Each item has its own sum, so 40 points of a potion and 40 of a spell pause nothing.
    @Test func eachItemCountsItsOwnSum() {
        var magic = CombatFighterMagic()
        var potion = Fixture.potion()
        potion.restores = 40
        var spell = Fixture.spell(.restoreHealth)
        spell.restores = 40
        magic.select(shout: nil, potion: potion)
        var held = CombatHeldSet()
        held.spells = [.right: spell.spell]
        _ = magic.take([spell], holding: held)
        magic.noteRestored(potion, in: .potion, cap: 75)
        magic.noteRestored(spell, in: .hand(.right), cap: 75)
        #expect(magic.pauses.isEmpty)
        magic.noteRestored(spell, in: .hand(.right), cap: 75)
        #expect(magic.pauses == Self.healthPause)
    }

    /// The pause of one value holds the other back too, and a new one replaces it.
    @Test func aRestoreThatLosesItsSlotPauses() {
        var magic = CombatFighterMagic()
        magic.select(shout: nil, potion: Fixture.potion())
        #expect(!magic.isEmpty)
        let spell = Fixture.spell(.restoreMagicka)
        var held = CombatHeldSet()
        held.spells = [.right: spell.spell]
        _ = magic.take([spell], holding: held)
        magic.select(shout: Fixture.shout(), potion: nil)
        #expect(magic.pauses == Self.healthPause)
        #expect(magic.shout != nil)
        magic.empty(.right)
        #expect(magic.pauses == [.restoreHealth: 10, .restoreMagicka: 10])
    }

    @Test func aLookForShotsLastsAQuarterSecond() {
        var magic = CombatFighterMagic()
        magic.lookForShots { true }
        #expect(magic.isShotComing)
        magic.advance(by: 0.2)
        magic.lookForShots { false }
        #expect(magic.isShotComing)
        magic.advance(by: 0.1)
        magic.lookForShots { false }
        #expect(!magic.isShotComing)
    }

    private static let healthPause: [CombatMagicKind: Float] = [
        .restoreHealth: 15, .restoreMagicka: 15
    ]

    @Test(arguments: [
        ClassCase(.attack, 0, .attack), ClassCase(.restoreHealth, 0, .restore),
        ClassCase(.ward, 0, .protection), ClassCase(.ward, 30, .longWard),
        ClassCase(.light, 0, .longEffect), ClassCase(.script, 0, .attack),
        ClassCase(.script, 30, .longEffect), ClassCase(.paralysis, 9, .shortEffect),
        ClassCase(.paralysis, 10, .longEffect), ClassCase(.command, 0, .longEffect),
        ClassCase(.command, 20, .shortEffect), ClassCase(.summon, 20, .shortEffect),
        ClassCase(.summon, 60, .longEffect)
    ])
    func eachKindHasItsClass(_ row: ClassCase) {
        #expect(row.kind.itemClass(duration: row.duration) == row.itemClass)
    }

    struct ClassCase: Sendable {
        let kind: CombatMagicKind
        let duration: Float
        let itemClass: CombatEquipmentClass

        init(_ kind: CombatMagicKind, _ duration: Float, _ itemClass: CombatEquipmentClass) {
            self.kind = kind
            self.duration = duration
            self.itemClass = itemClass
        }
    }
}
