// Whom a script's cast reaches, what it costs, and how long a concentration spell runs.
// See docs/skyrim/scripting/papyrus-spell-natives.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ScriptedCastTests {
    private typealias Spell = SpellbookFixture.Spell

    private static func holder(_ objectID: UInt32) -> ActorValueHolder {
        ActorValueHolder(
            key: .plugin(name: SpellbookFixture.pluginName, objectID: objectID),
            subject: .actor(base: FormID(0x0901))
        )
    }

    private static let mage = holder(0x9000)
    private static let guardsman = holder(0x9001)
    private static let trap = ReferenceKey.plugin(name: "base.esm", objectID: 0x9100)

    /// Fire and forget at a place. Its effect names a projectile.
    private static let groundSpellID: UInt32 = 0x0700
    private static var groundSpell: Data {
        SpellbookFixture.spell(
            formID: groundSpellID, editorID: "GroundFire",
            equipType: SpellbookFixture.Slot.eitherHand,
            spit: SpellbookFixture.spit(type: 0, chargeTime: 0, casting: 1, delivery: 4),
            effects: [SpellbookFixture.EffectSpec(SpellbookFixture.fireDamage, 40, 0, area: 15)]
        )
    }

    private let world = FakeMagicWorld()

    init() {
        world.holders = [Self.mage.key: Self.mage, Self.guardsman.key: Self.guardsman]
        world.runeTargets = [
            MeleeTarget(key: .player, feet: SIMD3(50, 0, 0)),
            MeleeTarget(key: Self.mage.key, feet: .zero),
            MeleeTarget(key: Self.guardsman.key, feet: SIMD3(100, 0, 0))
        ]
        world.castingPoints = [Self.trap: .zero, Self.mage.key: SIMD3(0, 0, 90)]
    }

    private func coordinator(magicka: Float = 100) throws -> MagicCoordinator {
        let index = try SpellbookFixture.index(extraRecords: [Self.groundSpell])
        let values = FixedActorValues(
            values: ActorValues(health: 100, magicka: magicka, stamina: 100)
        )
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: values, store: SpellbookFixture.effectStore(index: index),
            pluginName: SpellbookFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime(extraRecords: [Self.groundSpell]).0,
            values: values,
            spellPluginName: SpellbookFixture.pluginName, baselines: nil
        )
        return MagicCoordinator(world: world, data: data)
    }

    private func cast(
        _ spell: UInt32, from source: ReferenceKey, at target: ReferenceKey? = nil,
        blame: ReferenceKey? = nil
    ) -> ScriptedSpellCast {
        ScriptedSpellCast(
            spell: SpellbookFixture.key(spell), source: source, target: target, blame: blame
        )
    }

    /// Whom each spell hit reached since the last call.
    private func hits(_ coordinator: MagicCoordinator) -> [[ReferenceKey]] {
        coordinator.frameStep.takeCommands().compactMap {
            guard case let .spellHit(event) = $0 else { return nil }
            return event.hit.targets.map(\.key)
        }
    }

    @Test func aCastIsRefusedForAnAbilityAnUnknownSpellAndAnUnloadedSource() throws {
        let coordinator = try coordinator()
        let casts = coordinator.scriptCasts
        #expect(casts.cast(cast(0x0DED, from: Self.mage.key)) == .unknownSpell)
        #expect(casts.cast(cast(Spell.resistFire, from: Self.mage.key)) == .permanentSpell)
        world.unloaded = [Self.mage.key]
        #expect(casts.cast(cast(Spell.firebolt, from: Self.mage.key)) == .sourceNotLoaded)
        #expect(world.firedProjectiles.isEmpty)
    }

    /// A self spell with a target lands on the target, and not on its caster.
    @Test func aSelfSpellLandsOnTheNamedTarget() throws {
        let coordinator = try coordinator()
        coordinator.scriptCasts.cast(
            cast(Spell.fastHealing, from: Self.mage.key, at: Self.guardsman.key)
        )
        #expect(hits(coordinator) == [[Self.guardsman.key]])
        coordinator.scriptCasts.cast(cast(Spell.fastHealing, from: Self.trap))
        #expect(hits(coordinator).isEmpty, "an activator hits nobody directly")
    }

    /// The area of a self spell is around the source, and leaves the caster out. The blamed
    /// actor is the caster of an activator's spell.
    @Test func theAreaOfASelfSpellIsAroundTheSource() throws {
        let coordinator = try coordinator()
        coordinator.scriptCasts.cast(cast(Spell.fireStorm, from: Self.mage.key))
        #expect(
            hits(coordinator) == [[Self.mage.key], [.player, Self.guardsman.key]],
            "the heal has no area, so it lands on the caster"
        )
        coordinator.scriptCasts.cast(
            cast(Spell.fireStorm, from: Self.trap, blame: Self.guardsman.key)
        )
        #expect(hits(coordinator) == [[Self.mage.key, .player]])
    }

    /// Touch takes the named target at any range, else the nearest actor within reach.
    @Test func aTouchSpellFindsTheNearestActor() throws {
        let coordinator = try coordinator()
        coordinator.scriptCasts.cast(cast(Spell.touchOfDeath, from: Self.mage.key))
        #expect(hits(coordinator) == [[.player]])
        world.runeTargets = [MeleeTarget(key: Self.guardsman.key, feet: SIMD3(9000, 0, 0))]
        coordinator.scriptCasts.cast(cast(Spell.touchOfDeath, from: Self.mage.key))
        #expect(hits(coordinator).isEmpty)
        coordinator.scriptCasts.cast(
            cast(Spell.touchOfDeath, from: Self.mage.key, at: Self.guardsman.key)
        )
        #expect(hits(coordinator) == [[Self.guardsman.key]])
    }

    /// Without a target, a target-actor spell takes the NPC's combat target, the actor under
    /// the player's aim, and nobody for an activator.
    @Test func aTargetActorSpellPicksItsTarget() throws {
        let coordinator = try coordinator()
        coordinator.scriptCasts.cast(cast(Spell.sparkAtTarget, from: Self.mage.key))
        #expect(hits(coordinator).isEmpty)
        world.combatTargets[Self.mage.key] = Self.guardsman.key
        coordinator.scriptCasts.cast(cast(Spell.sparkAtTarget, from: Self.mage.key))
        #expect(hits(coordinator) == [[Self.guardsman.key]])
        world.aim = SpellAim(target: Self.mage.key)
        coordinator.scriptCasts.cast(cast(Spell.sparkAtTarget, from: .player))
        #expect(hits(coordinator) == [[Self.mage.key]])
        coordinator.scriptCasts.cast(cast(Spell.sparkAtTarget, from: Self.trap))
        #expect(hits(coordinator).isEmpty)
    }

    /// An aimed spell fires, for free. The blame counts only for a source that is no actor.
    @Test func anAimedSpellFiresItsProjectile() throws {
        let coordinator = try coordinator(magicka: 0)
        let casts = coordinator.scriptCasts
        casts.cast(cast(
            Spell.firebolt, from: Self.mage.key, at: Self.guardsman.key, blame: .player
        ))
        casts.cast(cast(Spell.firebolt, from: Self.trap, blame: .player))
        casts.cast(cast(Spell.firebolt, from: Self.trap))
        #expect(world.scriptedShots.map(\.source) == [Self.mage.key, Self.trap, Self.trap])
        #expect(world.scriptedShots.map(\.target) == [Self.guardsman.key, nil, nil])
        #expect(world.firedProjectiles.map(\.caster) == [Self.mage.key, .player, Self.trap])
        #expect(world.firedProjectiles.map(\.hasNoCaster) == [false, false, true])
        #expect(world.firedProjectiles.map(\.earnsSkillOnLanding) == [false, true, false])
        #expect(world.spellCasts.isEmpty, "no OnSpellCast")
    }

    /// An actor's concentration spell applies in the call, in the next update, and then every
    /// quarter second, until its source is interrupted. An activator keeps only an aimed one,
    /// which launches from its first update.
    @Test func aConcentrationSpellKeepsRunning() throws {
        let coordinator = try coordinator()
        let casts = coordinator.scriptCasts
        casts.cast(cast(Spell.healOther, from: Self.mage.key, at: Self.guardsman.key))
        #expect(casts.channels.map(\.source) == [Self.mage.key])
        for _ in 0 ..< 5 {
            casts.advance(delta: 0.5)
        }
        #expect(hits(coordinator).count == 6)
        let (first, second) = (casts.interrupt(Self.mage.key), casts.interrupt(Self.mage.key))
        #expect(first && !second)
        casts.advance(delta: 1)
        #expect(hits(coordinator).isEmpty)

        casts.cast(cast(Spell.healOther, from: Self.trap, at: Self.guardsman.key))
        #expect(casts.channels.isEmpty)
        casts.cast(cast(Spell.flamestream, from: Self.trap))
        #expect(casts.channels.map(\.source) == [Self.trap])
        #expect(hits(coordinator).count == 1, "only the heal of the trap, once")
        casts.advance(delta: 0.5)
        #expect(!casts.channels.isEmpty)
        casts.advance(delta: 3.5)
        #expect(casts.channels.isEmpty, "its cast duration of 4 s is over")
    }

    @Test func aConcentrationSpellEndsWithoutMagickaOrCaster() throws {
        let coordinator = try coordinator(magicka: 0)
        let casts = coordinator.scriptCasts
        let healing = cast(Spell.healOther, from: Self.mage.key, at: Self.guardsman.key)
        casts.cast(healing)
        #expect(!casts.channels.isEmpty, "the start is free")
        casts.advance(delta: 0.1)
        #expect(casts.channels.isEmpty)

        let rich = try self.coordinator()
        rich.scriptCasts.cast(healing)
        world.dead = [Self.mage.key]
        rich.scriptCasts.advance(delta: 0.1)
        #expect(rich.scriptCasts.channels.isEmpty)
    }

    /// `DoCombatSpellApply` pays only for a fire-and-forget spell with no charge time.
    @Test func aCombatApplyNeedsTheCostOfAnInstantSpell() throws {
        let coordinator = try coordinator(magicka: 0)
        var instant = cast(Spell.unresistedBolt, from: Self.mage.key)
        instant.isCombatApply = true
        #expect(coordinator.scriptCasts.cast(instant) == .insufficientMagicka)
        var charged = cast(Spell.fastHealing, from: Self.mage.key)
        charged.isCombatApply = true
        #expect(coordinator.scriptCasts.cast(charged) == nil)
        #expect(world.spellCasts == [SpellbookFixture.key(Spell.fastHealing)])

        var ability = cast(Spell.resistFire, from: Self.mage.key)
        ability.isCombatApply = true
        #expect(coordinator.scriptCasts.cast(ability) == nil)
        #expect(coordinator.effects?.active(on: Self.mage).isEmpty == false)
    }

    /// An object uses its own casting point as the place. An NPC has no place for a spell
    /// with a projectile.
    @Test func aSpellForAPlaceLandsAtTheCastingPoint() throws {
        let coordinator = try coordinator(magicka: 1000)
        coordinator.scriptCasts.cast(cast(Self.groundSpellID, from: Self.trap))
        #expect(hits(coordinator).first?.contains(Self.guardsman.key) == true)
        #expect(coordinator.scriptCasts.cast(cast(Self.groundSpellID, from: Self.mage.key)) == nil)
        #expect(hits(coordinator).isEmpty)
        world.castingPoints = [:]
        coordinator.scriptCasts.cast(cast(Self.groundSpellID, from: Self.trap))
        #expect(hits(coordinator).isEmpty)
    }

    /// The effect of a held cast goes on while its caster casts it.
    @Test func anEffectGoesOnWithItsCast() throws {
        let coordinator = try coordinator()
        coordinator.scriptCasts.cast(
            cast(Spell.healOther, from: Self.mage.key, at: Self.guardsman.key)
        )
        func effect(of spell: UInt32) -> ActiveEffect {
            ActiveEffect(
                sequence: 1,
                source: ActiveEffectSource(kind: .spell, record: SpellbookFixture.key(spell)),
                effect: SpellbookFixture.key(SpellbookFixture.restoreHealth),
                caster: Self.mage.key, mode: .constant, isDetrimental: false, duration: 1,
                values: []
            )
        }
        let casts = coordinator.heldCasts
        #expect(casts.goesOn(effect(of: Spell.healOther), on: Self.guardsman))
        #expect(!casts.goesOn(effect(of: Spell.firebolt), on: Self.guardsman))
        coordinator.scriptCasts.interrupt(Self.mage.key)
        #expect(!casts.goesOn(effect(of: Spell.healOther), on: Self.guardsman))
    }
}
