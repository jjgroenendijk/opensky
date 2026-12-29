// What the session's magic makes of an NPC fighter's spells
// (docs/skyrim/combat/magic-choice.md).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import Testing

@MainActor
struct CombatMagicItemReadsTests {
    private typealias Fixture = MagicSourceFixture
    private static let mage = ReferenceKey.generated(7)
    private static let foe = ReferenceKey.generated(8)

    private let world = FakeCoordinatorWorld()
    private let coordinator: CombatCoordinator

    init() {
        coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
        var caster = CombatCaster()
        caster.magicka = 60
        caster.magickaMaximum = 100
        world.magicPort.casters[Self.mage] = caster
    }

    private var magic: any CombatMagicWorld {
        coordinator.loopWorld.combatMagic
    }

    private func item(_ source: NPCMagicSource) -> CombatMagicItem? {
        world.magicPort.sources[Self.mage] = [source]
        return magic.facts(of: Self.mage, against: Self.foe).items.first
    }

    @Test func aSpellKeepsItsRatingUseAndCost() throws {
        let made = try #require(item(Fixture.spell(charge: 0.5)))
        #expect(made.use.kind == .attack)
        #expect(made.rating == 45)
        #expect(made.cost == 20)
        #expect(made.chargeSeconds == 0.5)
        #expect(made.slots == .eitherHand)
        #expect(made.needsAim)
        #expect(!made.targetsSelf)
        #expect(made.range == nil, "no projectile record says how far it flies")
        let facts = magic.facts(of: Self.mage, against: Self.foe)
        #expect(facts.magicka == 60)
        #expect(facts.magickaMaximum == 100)
    }

    @Test func aResistanceOfTheTargetLowersTheRating() throws {
        world.values[Self.foe] = [44: 50]
        #expect(try item(Fixture.spell())?.rating == 22.5)
    }

    @Test func aSpellAtTheTargetReaches4096Units() throws {
        let made = try item(Fixture.spell(shape: .init(delivery: 3)))
        #expect(made?.range == CombatMagicRange.placed)
        #expect(made?.needsAim == true)
    }

    @Test func aHealGivesBackItsMagnitude() throws {
        let made = try #require(item(Fixture.spell(shape: .init(delivery: 0, flags: []))))
        #expect(made.use.kind == .restoreHealth)
        #expect(made.targetsSelf)
        #expect(made.restores == 30)
    }

    @Test func aRunningSpellAndAFailedConditionShow() throws {
        let source = try Fixture.spell()
        world.magicPort.running = [source.key]
        world.magicPort.refusing = [Self.foe]
        let made = try #require(item(source))
        #expect(made.isActive)
        #expect(!made.conditionsPass)
        world.magicPort.running = []
        world.magicPort.refusing = [Self.mage]
        let again = magic.refreshed(made, of: Self.mage, against: Self.foe)
        #expect(!again.isActive)
        #expect(again.conditionsPass)
    }

    /// The highest level wins among the bodies within 1024 units.
    @Test func aReanimationTakesTheStrongestBodyInReach() throws {
        let source = try Fixture.spell(shape: .init(archetype: 22, delivery: 3, flags: []))
        #expect(item(source)?.conditionsPass == false)
        let far = ReferenceKey.generated(20)
        let near = ReferenceKey.generated(21)
        world.actors = [
            CombatActorObservation(key: Self.mage, feet: .zero),
            CombatActorObservation(key: Self.foe, feet: SIMD3(10, 0, 0)),
            CombatActorObservation(key: far, feet: SIMD3(1025, 0, 0), isDead: true),
            CombatActorObservation(key: near, feet: SIMD3(1024, 0, 0), isDead: true)
        ]
        #expect(item(source)?.corpse == near)
        world.magicPort.refusing = [near]
        #expect(item(source)?.corpse == nil)
    }

    @Test func aFighterWithoutCastingHasNoItems() throws {
        world.magicPort.sources[Self.mage] = try [Fixture.spell()]
        coordinator.panels.isActorCastingEnabled = false
        #expect(magic.facts(of: Self.mage, against: Self.foe).items.isEmpty)
        #expect(magic.caster(of: Self.mage) == nil)
        coordinator.panels.isActorCastingEnabled = true
        #expect(magic.caster(of: Self.mage) != nil)
        #expect(magic.facts(of: Self.foe, against: Self.mage).items.isEmpty)
    }

    /// A shout counts while at most 5 s of recovery are left.
    @Test func aRecoveringVoiceListsNoShout() throws {
        let spell = try Fixture.spell()
        var shout = NPCMagicSource(
            origin: .shout(.generated(50)), key: spell.key, effects: spell.effects
        )
        shout.delivery = .aimed
        #expect(item(shout)?.slots == .fixed(.voice))
        world.magicPort.casters[Self.mage]?.voice.recovery = 5
        #expect(item(shout) != nil)
        world.magicPort.casters[Self.mage]?.voice.recovery = 5.1
        #expect(item(shout) == nil)
    }

    @Test func theRaceDecidesTheSlots() throws {
        typealias Reads = CombatMagicItemReads
        var spell = try Fixture.spell()
        let oneHand = RaceWeaponRule(equipmentTypes: nil, hands: .leftHand, dualWields: false)
        #expect(Reads.slots(of: spell, rule: .any) == .eitherHand)
        #expect(Reads.slots(of: spell, rule: oneHand) == .fixed(.leftHand))
        spell.hands = .fixed([.rightHand, .leftHand])
        #expect(Reads.slots(of: spell, rule: .any) == .fixed(.bothHands))
        spell.hands = nil
        #expect(Reads.slots(of: spell, rule: .any) == nil)
        var staff = NPCMagicSource(origin: .staff(FormID(5)), key: spell.key, effects: [])
        staff.hands = .fixed(.rightHand)
        #expect(Reads.slots(of: staff, rule: .any) == .fixed(.rightHand))
        var mute = RaceWeaponRule.any
        mute.staffsInEitherHand = true
        mute.hasVoice = false
        mute.hasPotionSlot = false
        #expect(Reads.slots(of: staff, rule: mute) == .eitherHand)
        let shout = NPCMagicSource(origin: .shout(.generated(5)), key: spell.key, effects: [])
        let potion = NPCMagicSource(origin: .potion(FormID(6)), key: spell.key, effects: [])
        #expect(Reads.slots(of: shout, rule: mute) == nil)
        #expect(Reads.slots(of: potion, rule: mute) == nil)
        #expect(Reads.slots(of: potion, rule: .any) == .fixed(.potion))
    }

    @Test func onlyAFinishedReleaseCountsAsACast() {
        #expect(magic.release(in: .right, by: Self.mage))
        world.magicPort.finishesCasts = false
        #expect(!magic.release(in: .right, by: Self.mage))
        #expect(!magic.shout(.generated(3), by: Self.mage))
        #expect(coordinator.shared.actorCastCount == 1)
        #expect(coordinator.combatLoopSnapshot.actorCastCount == 1)
        magic.stop(in: .left, by: Self.mage)
        #expect(world.magicPort.stops == [Self.mage])
    }

    /// Only hostile magic in the hands gives the target a range.
    @Test func theHeldRangeCountsHostileMagicOnly() throws {
        #expect(magic.heldRange(of: Self.mage) == nil)
        world.magicPort.held[Self.mage] = try [
            Fixture.spell(shape: .init(delivery: 3, flags: []))
        ]
        #expect(magic.heldRange(of: Self.mage) == nil)
        world.magicPort.held[Self.mage] = try [Fixture.spell(shape: .init(delivery: 3))]
        #expect(magic.heldRange(of: Self.mage) == 4096)
    }

    /// The spell carries the weapon it makes, which the choice of a weapon then scores.
    @Test func aBoundWeaponSpellCarriesItsWeapon() throws {
        let items = try CombatNPCArcherShotTests.archerItems()
        let coordinator = CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
        world.magicPort.sources[Self.mage] = try [Fixture.spell(
            shape: .init(archetype: 17, delivery: 0, flags: [])
        )]
        world.magicPort.boundWeapon = FormID(0x800)
        let magic = coordinator.loopWorld.combatMagic
        let made = try #require(magic.facts(of: Self.mage, against: Self.foe).items.first)
        #expect(made.use.kind == .boundWeapon)
        #expect(made.boundWeapon?.item == FormID(0x800))
        #expect(made == made)
    }
}
