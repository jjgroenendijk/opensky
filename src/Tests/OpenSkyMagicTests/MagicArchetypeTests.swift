// The archetype rules over synthetic MGEF records: what each archetype plans to,
// what it forces on an actor, and what it asks the world to do. Semantics: the
// Creation Kit wiki Magic Effect page, cited at `MagicArchetypeRule`.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import Testing

@MainActor
struct MagicArchetypeTests {
    private typealias Archetype = ActiveEffectFixture.Archetype

    /// One world per suite instance, which the cloak tests configure.
    private let world = FakeMagicWorld()

    private static func store() throws -> MagicEffectStore {
        let file = try ActiveEffectFixture.plugin(
            records: ActiveEffectFixture.effectRecords + ActiveEffectFixture.archetypeRecords
        )
        return MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)])
    }

    private func makeCoordinator() throws -> MagicCoordinator {
        var data = MagicSessionData()
        data.effects = try MagicEffectsData(
            values: FixedActorValues(),
            store: Self.store(),
            pluginName: ActiveEffectFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        return MagicCoordinator(world: world, data: data)
    }

    private static func entry(_ formID: UInt32, magnitude: Float, duration: UInt32 = 0)
        -> MagicItemEffect
    {
        MagicItemEffect(
            effect: FormID(formID), magnitude: magnitude, area: 0, duration: duration,
            conditions: ConditionList()
        )
    }

    @discardableResult
    private static func cast(
        _ formID: UInt32,
        magnitude: Float,
        duration: UInt32 = 0,
        on coordinator: MagicCoordinator
    ) -> [ActiveEffect] {
        coordinator.withEffects { runtime in
            runtime.apply(
                [entry(formID, magnitude: magnitude, duration: duration)],
                fromPlugin: ActiveEffectFixture.pluginName,
                source: ActiveEffectSource(
                    kind: .spell,
                    record: .plugin(name: "base.esm", objectID: 0x600)
                ),
                caster: .player,
                on: .player
            )
        } ?? []
    }

    private static func plan(_ formID: UInt32, magnitude: Float, duration: UInt32)
        throws -> MagicEffectPlanner.Outcome
    {
        let effect = try #require(store().effect(
            ResolvedFormID(plugin: ActiveEffectFixture.pluginName, objectID: formID)
        ))
        return MagicEffectPlanner.plan(
            effect: effect, entry: entry(formID, magnitude: magnitude, duration: duration)
        )
    }

    // MARK: - Rules and planning

    @Test func everyRuleNamesItsArchetypeFamily() {
        #expect(MagicArchetypeRule.rule(for: .script) == .carrier)
        #expect(MagicArchetypeRule.rule(for: .absorb) == .absorb)
        #expect(MagicArchetypeRule.rule(for: .calm) == .influence(.calm))
        #expect(MagicArchetypeRule.rule(for: .cureDisease) == .dispel(.disease))
        #expect(MagicArchetypeRule.rule(for: .cloak) == .world(.cloak))
        #expect(MagicArchetypeRule.rule(for: .slowTime) == .world(.slowTime))
        #expect(MagicArchetypeRule.rule(for: .invisibility) == .heldFlag(actorValue: 54))
        #expect(MagicArchetypeRule.rule(for: .summonCreature) == .world(.summon))
        #expect(MagicArchetypeRule.rule(for: .light) == .world(.light))
        #expect(MagicArchetypeRule.rule(for: .werewolf) == .world(.beastForm))
        #expect(MagicArchetypeRule.rule(for: .vampireLord) == .world(.beastForm))
        #expect(MagicArchetypeRule.rule(for: .lock) == .carrier)
        #expect(MagicArchetypeRule.rule(for: .valueAndParts) == .valueAndParts)
        #expect(MagicArchetypeRule.rule(for: .unknown13) == nil)
        #expect(MagicArchetypeRule.rule(for: .banish)?.capsTargetLevel == true)
        #expect(MagicArchetypeRule.rule(for: .detectLife)?.needsDuration == true)
        #expect(MagicArchetypeRule.rule(for: .light)?.needsDuration == true)
        #expect(MagicArchetypeRule.rule(for: .calm)?.capsTargetLevel == true)
        #expect(MagicArchetypeRule.rule(for: .paralysis)?.capsTargetLevel == false)
    }

    /// Invisibility holds its actor value at 1, never at -1, whatever the flags say.
    @Test func aHeldFlagPlansAsAPositiveHeldValue() throws {
        let outcome = try Self.plan(Archetype.invisibility, magnitude: 0, duration: 30)
        guard case let .apply(application) = outcome else {
            Issue.record("expected an application, got \(outcome)")
            return
        }
        #expect(application.mode == .modifier)
        #expect(!application.isDetrimental)
        #expect(application.values.map(\.index) == [54])
        #expect(application.values.map(\.magnitude) == [1])
    }

    /// An archetype that only acts while it runs does nothing without a duration.
    @Test func anInfluenceWithNoDurationIsCounted() throws {
        let outcome = try Self.plan(Archetype.calm, magnitude: 10, duration: 0)
        #expect(outcome == .skip(.needsDuration(.calm)))
    }

    @Test func paralysisWithoutRecoverIsCounted() throws {
        let file = try ActiveEffectFixture.plugin(records: [
            ActiveEffectFixture.magicEffect(
                formID: 0x50, editorID: "LoosePara", name: "Loose",
                data: ActiveEffectFixture.data(archetype: 21, primaryValue: 53)
            )
        ])
        let store = MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)])
        let effect = try #require(store.effect(
            ResolvedFormID(plugin: ActiveEffectFixture.pluginName, objectID: 0x50)
        ))
        let outcome = MagicEffectPlanner.plan(
            effect: effect, entry: Self.entry(0x50, magnitude: 1, duration: 5)
        )
        #expect(outcome == .skip(.needsRecover(.paralysis)))
    }

    /// With no ward up, a cast has no strength.
    @Test func withoutAWardACastHasNoStrength() throws {
        let coordinator = try makeCoordinator()
        let holder = try #require(coordinator.world.actorValueHolder(for: .player))
        #expect(coordinator.archetypeActions.castStrength(on: holder) == 0)
    }

    // MARK: - Influence

    @Test func calmUpToItsLevelCalmsTheTarget() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.calm, magnitude: 9, duration: 30, on: coordinator)
        #expect(coordinator.archetypeActions.influence(of: .player).isCalmed)
        #expect(coordinator.archetypeActions.influence(of: .player).refusesCombat)
        #expect(coordinator.archetypeActions.endCalm(of: .generated(99)) == 0)
        #expect(coordinator.archetypeActions.influence(of: .player).isCalmed)
        #expect(coordinator.archetypeActions.endCalm(of: .player) == 1)
        #expect(!coordinator.archetypeActions.influence(of: .player).isCalmed)
        #expect(coordinator.archetypeActions.endCalm(of: .player) == 0)
    }

    /// UESP "Skyrim:Pickpocket": Harmony, a calm cast from self over an area, makes its
    /// targets forget a catch. A calm without an area, or on its own caster, does not.
    @Test func aCalmFromAroundItsCasterForgetsAPickpocketCatch() throws {
        let coordinator = try makeCoordinator()
        let npc = ReferenceKey.plugin(name: "base.esm", objectID: 0x700)
        for (area, caster) in [(UInt32(0), npc), (20, .player), (20, npc)] {
            _ = coordinator.withEffects { runtime in
                runtime.apply(
                    [MagicItemEffect(
                        effect: FormID(Archetype.calm), magnitude: 9, area: area, duration: 30,
                        conditions: ConditionList()
                    )],
                    fromPlugin: ActiveEffectFixture.pluginName,
                    source: ActiveEffectSource(kind: .spell, record: npc),
                    caster: caster,
                    on: .player
                )
            }
        }
        #expect(world.forgottenCatches == [.player])
    }

    /// "up to level <MAG>": a level-1 target resists a magnitude below 1.
    @Test func calmAboveItsLevelCapIsRefused() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.calm, magnitude: 0.5, duration: 30, on: coordinator)
        #expect(coordinator.archetypeActions.influence(of: .player).isNone)
        #expect(coordinator.effects?.tally.skips[.aboveLevelCap(.calm)] == 1)
    }

    @Test func turnUndeadNeedsTheUndeadKeyword() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.turnUndead, magnitude: 20, duration: 30, on: coordinator)
        #expect(!coordinator.archetypeActions.influence(of: .player).isFrightened)
        #expect(coordinator.effects?.tally.skips[.notUndead] == 1)

        world.undead = [.player]
        Self.cast(Archetype.turnUndead, magnitude: 20, duration: 30, on: coordinator)
        #expect(coordinator.archetypeActions.influence(of: .player).flees)
    }

    @Test func rallyOutweighsFear() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.demoralize, magnitude: 20, duration: 30, on: coordinator)
        #expect(coordinator.archetypeActions.influence(of: .player).flees)
        Self.cast(Archetype.rally, magnitude: 20, duration: 30, on: coordinator)
        #expect(!coordinator.archetypeActions.influence(of: .player).flees)
    }

    // MARK: - Dispels

    @Test func dispelRemovesTimedEffects() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.frenzy, magnitude: 20, duration: 30, on: coordinator)
        #expect(coordinator.archetypeActions.influence(of: .player).isFrenzied)
        Self.cast(Archetype.dispel, magnitude: 1, on: coordinator)
        #expect(coordinator.effects?.active(on: .player).isEmpty == true)
    }

    @Test func cureParalysisRemovesOnlyParalysis() throws {
        let coordinator = try makeCoordinator()
        Self.cast(ActiveEffectFixture.paralyze, magnitude: 1, duration: 10, on: coordinator)
        Self.cast(Archetype.frenzy, magnitude: 20, duration: 30, on: coordinator)
        #expect(coordinator.archetypeActions.influence(of: .player).isParalysed)
        Self.cast(Archetype.cureParalysis, magnitude: 1, on: coordinator)
        #expect(!coordinator.archetypeActions.influence(of: .player).isParalysed)
        #expect(coordinator.archetypeActions.influence(of: .player).isFrenzied)
    }

    /// The Script archetype "has no effect other than any Papyrus Scripts", so it
    /// is stored for `HasMagicEffect` and moves nothing.
    @Test func aScriptEffectIsStoredAndDoesNothingElse() throws {
        let coordinator = try makeCoordinator()
        let stored = Self.cast(Archetype.script, magnitude: 0, duration: 10, on: coordinator)
        #expect(stored.count == 1)
        #expect(coordinator.archetypeActions.influence(of: .player).isNone)
        #expect(coordinator.effects?.worldActions.isEmpty == true)
    }

    // MARK: - World actions

    /// A running stagger blocks the next one until it ends.
    @Test func staggerReachesTheWorldOncePerDuration() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.stagger, magnitude: 0.5, duration: 2, on: coordinator)
        Self.cast(Archetype.stagger, magnitude: 0.5, duration: 2, on: coordinator)
        #expect(coordinator.frameStep.takeCommands() == [.stagger(.player, magnitude: 0.5)])
    }

    @Test func spawnHazardPlacesTheAssociatedHazard() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.spawnHazard, magnitude: 10, on: coordinator)
        let hazard = ReferenceKey(resolved: ResolvedFormID(
            plugin: ActiveEffectFixture.pluginName, objectID: Archetype.hazard
        ))
        var launch = HazardLaunch(creator: .player, area: 0, duration: 0)
        launch.magnitude = 10
        launch.maker = try Self.launch(in: coordinator.frameStep.takeCommands(), of: hazard)?.maker
        Self.cast(Archetype.spawnHazard, magnitude: 10, on: coordinator)
        #expect(try Self.launch(in: coordinator.frameStep.takeCommands(), of: hazard) == launch)
    }

    /// The hazard goes with an effect that is dispelled, and outlives one that ran its time.
    @Test func onlyAnEarlyEndOfTheEffectEndsItsHazard() throws {
        let coordinator = try makeCoordinator()
        let hazard = ReferenceKey(resolved: ResolvedFormID(
            plugin: ActiveEffectFixture.pluginName, objectID: Archetype.hazard
        ))
        Self.cast(Archetype.spawnHazard, magnitude: 0, duration: 5, on: coordinator)
        let maker = try #require(
            Self.launch(in: coordinator.frameStep.takeCommands(), of: hazard)?.maker
        )
        _ = coordinator.itemUse.dispelEffects(on: .player) { _ in true }
        #expect(coordinator.frameStep.takeCommands().contains(.endHazards(maker)))

        Self.cast(Archetype.spawnHazard, magnitude: 0, duration: 5, on: coordinator)
        _ = coordinator.frameStep.takeCommands()
        let commands = (0 ..< 60).flatMap { _ in
            coordinator.frameStep.advanceEffects(delta: 0.1)
        }
        #expect(coordinator.effects?.active(on: .player).isEmpty == true)
        #expect(!commands.contains {
            if case .endHazards = $0 { true } else { false }
        })
    }

    private static func launch(
        in commands: [MagicCommand], of hazard: ReferenceKey
    ) throws -> HazardLaunch? {
        commands.lazy.compactMap { command in
            guard case .spawnHazard(hazard, at: .player, let launch) = command else { return nil }
            return launch
        }.first
    }

    /// "You may only have one cloak spell active at any given time."
    @Test func aSecondCloakReplacesTheFirst() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.cloak, magnitude: 200, duration: 60, on: coordinator)
        Self.cast(Archetype.cloak, magnitude: 300, duration: 60, on: coordinator)
        let cloaks = coordinator.effects?.active(on: .player) ?? []
        #expect(cloaks.map(\.peakMagnitude) == [300])
    }
}

extension MagicArchetypeTests {
    // MARK: - Slow Time

    @Test func slowTimeSlowsTheWorldMoreThanThePlayer() throws {
        let coordinator = try makeCoordinator()
        #expect(coordinator.slowTimeClock.timeScales == .normal)
        Self.cast(Archetype.slowTime, magnitude: 0.3, duration: 8, on: coordinator)
        #expect(coordinator.slowTimeClock.timeScales == MagicTimeScales(world: 0.3, player: 0.6))
    }

    /// Quick Reflexes sets entry point 70 to 1: the player is not slowed at all.
    @Test func entryPoint70SetsThePlayersShare() throws {
        let coordinator = try makeCoordinator()
        world.perkValues[.modPlayerMagicSlowdown] = 1
        Self.cast(Archetype.slowTime, magnitude: 0.05, duration: 1, on: coordinator)
        #expect(coordinator.slowTimeClock.timeScales == MagicTimeScales(world: 0.05, player: 1))
    }

    /// The second one replaces the first, and the end of either gives normal speed.
    @Test func oneSlowTimeHoldsTheWorld() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.slowTime, magnitude: 0.3, duration: 8, on: coordinator)
        Self.cast(Archetype.slowTime, magnitude: 0.5, duration: 8, on: coordinator)
        #expect(coordinator.slowTimeClock.timeScales == MagicTimeScales(world: 0.5, player: 0.6))
        let first = try #require(coordinator.effects?.active(on: .player).first).sequence
        _ = coordinator.itemUse.dispelEffects(on: .player) { $0.sequence == first }
        #expect(coordinator.slowTimeClock.timeScales == .normal)
    }

    /// Without a start since the load, the running effect sets the speeds.
    @Test func aLoadedSlowTimeStillSlowsTheWorld() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.slowTime, magnitude: 0.3, duration: 8, on: coordinator)
        coordinator.slowTime = .unread
        #expect(coordinator.slowTimeClock.timeScales == MagicTimeScales(world: 0.3, player: 0.6))
    }

    /// 8 s at 0.3 becomes 16 s on the player's clock: 26.7 real seconds, or 8 s of the world.
    @Test func slowTimeLastsLongerOnThePlayersClock() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.slowTime, magnitude: 0.3, duration: 8, on: coordinator)
        let effect = try #require(coordinator.effects?.active(on: .player).first)
        #expect(abs(effect.duration - 16) < 1e-4)
        for _ in 0 ..< 390 {
            _ = coordinator.frameStep.advanceEffects(delta: 0.02)
        }
        #expect(coordinator.slowTimeClock.timeScales != .normal)
        for _ in 0 ..< 20 {
            _ = coordinator.frameStep.advanceEffects(delta: 0.02)
        }
        #expect(coordinator.slowTimeClock.timeScales == .normal)
        #expect(coordinator.effects?.active(on: .player).isEmpty == true)
    }

    // MARK: - Readout

    @Test func theReadoutNamesAnArchetypeWithNoActorValue() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.calm, magnitude: 9, duration: 30, on: coordinator)
        let snapshot = coordinator.effectsPanel.magicEffectControlSnapshot
        let line = snapshot.playerEffects.first?.line ?? ""
        #expect(line.contains("calm: \(MagicArchetypeRule.influence(.calm).summary)"))
        #expect(line.contains("at magnitude 9.0"))
        #expect(MagicEffectControlReadout.influenceText(for: snapshot).contains("calmed"))
    }
}

extension MagicArchetypeTests {
    // MARK: - Stacking

    /// Casts the peak modifier from `spell`, and answers the sequences left running.
    private func castPeak(
        spell: UInt32, by caster: ReferenceKey, on coordinator: MagicCoordinator
    ) -> [UInt64] {
        _ = coordinator.withEffects { runtime in
            runtime.apply(
                [Self.entry(ActiveEffectFixture.peakResist, magnitude: 10, duration: 20)],
                fromPlugin: ActiveEffectFixture.pluginName,
                source: ActiveEffectSource(
                    kind: .spell, record: .plugin(name: "base.esm", objectID: spell)
                ),
                caster: caster,
                on: .player
            )
        }
        return coordinator.effects?.active(on: .player).map(\.sequence) ?? []
    }

    /// Only the same spell by the same caster replaces its older peak cast.
    @Test func aRecastPeakSpellReplacesOnlyItsOwnOlderCast() throws {
        let coordinator = try makeCoordinator()
        let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x700)
        let first = castPeak(spell: 0x51, by: .player, on: coordinator)
        let again = castPeak(spell: 0x51, by: .player, on: coordinator)
        #expect(again.count == 1)
        #expect(again != first)
        #expect(castPeak(spell: 0x52, by: .player, on: coordinator).count == 2)
        #expect(castPeak(spell: 0x51, by: other, on: coordinator).count == 3)
    }
}
