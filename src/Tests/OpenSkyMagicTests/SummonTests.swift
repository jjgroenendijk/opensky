// Summon Creature and Reanimate over synthetic MGEF records: the limit entry point 68
// sets, the end of the effect, and only the dead rising. Semantics: CK wiki "Magic
// Effect" and UESP "Skyrim:Conjuration".

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import Testing

@MainActor
struct SummonTests {
    private typealias Archetype = ActiveEffectFixture.Archetype
    private static let spell = SpellbookFixture.key(SpellbookFixture.Spell.firebolt)
    private static let victim = ReferenceKey.plugin(name: "base.esm", objectID: 0x0900)

    private let world = FakeMagicWorld()

    private func makeCoordinator() throws -> MagicCoordinator {
        let file = try ActiveEffectFixture.plugin(
            records: ActiveEffectFixture.effectRecords + ActiveEffectFixture.archetypeRecords
        )
        world.holders[Self.victim] = ActorValueHolder(
            key: Self.victim, subject: .actor(base: FormID(0x0F01)), cell: nil
        )
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            pluginName: ActiveEffectFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime().0, values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName, baselines: nil
        )
        return MagicCoordinator(world: world, data: data)
    }

    @discardableResult
    private static func cast(
        _ formID: UInt32, on target: ReferenceKey, by caster: ReferenceKey = .player,
        _ coordinator: MagicCoordinator
    ) -> [ActiveEffect] {
        guard let holder = coordinator.world.actorValueHolder(for: target) else { return [] }
        return coordinator.withEffects { runtime in
            runtime.apply(
                [MagicItemEffect(
                    effect: FormID(formID), magnitude: 10, area: 0, duration: 60,
                    conditions: ConditionList()
                )],
                fromPlugin: ActiveEffectFixture.pluginName,
                source: ActiveEffectSource(
                    kind: .spell, record: spell
                ),
                caster: caster,
                on: holder
            )
        } ?? []
    }

    @Test func aSummonAppearsAndGoesWhenItsEffectEnds() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.summon, on: .player, coordinator)
        #expect(world.summoned.map(\.base) == [FormID(Archetype.summonedActor)])
        #expect(coordinator.commanded.map(\.kind) == [.summoned])

        for _ in 0 ..< 610 {
            _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        }
        #expect(coordinator.commanded.isEmpty)
        coordinator.summonCommands.advanceCommanded(delta: 2)
        #expect(world.releasedActors.map(\.actor) == [.generated(1)])
    }

    /// The effects of a caster that unloads end, those of the player go on.
    @Test(arguments: [ReferenceKey.generated(50), .player])
    func theEffectsOfAnUnloadedCasterEnd(caster: ReferenceKey) throws {
        let coordinator = try makeCoordinator()
        world.dead = [Self.victim]
        world.residents = [.generated(50), Self.victim]
        Self.cast(Archetype.reanimate, on: Self.victim, by: caster, coordinator)
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(coordinator.commanded.map { $0.caster } == [caster])

        // The raised actor leaves first, so its effect is no longer on a loaded actor.
        world.residents = [.generated(50)]
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(coordinator.commanded.count == 1)
        world.residents = []
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(coordinator.commanded.isEmpty == (caster != .player))
        #expect(world.releasedActors.isEmpty == (caster == .player))
        let holder = try #require(world.holders[Self.victim])
        #expect(coordinator.effects?.state(of: holder).isEmpty == (caster != .player))
    }

    /// `fSummonedCreatureFadeOutSeconds` (1.5): halfway through, the summon is half faded.
    @Test func aDismissedSummonFadesOverTheSettingsTime() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.summon, on: .player, coordinator)
        world.dead = [.generated(1)]
        coordinator.summonCommands.advanceCommanded(delta: 0)
        #expect(coordinator.summonCommands.summonFades == [.generated(1): 0])
        coordinator.summonCommands.advanceCommanded(delta: 0.75)
        #expect(abs((coordinator.summonCommands.summonFades[.generated(1)] ?? 0) - 0.5) < 0.001)
        coordinator.summonCommands.advanceCommanded(delta: 0.75)
        #expect(coordinator.summonCommands.summonFades.isEmpty)
    }

    @Test func aSummonThatDiesFadesAndItsEffectEnds() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.summon, on: .player, coordinator)
        world.dead = [.generated(1)]
        coordinator.summonCommands.advanceCommanded(delta: 0)
        #expect(coordinator.commanded.isEmpty)
        #expect(world.releasedActors.isEmpty)
        coordinator.summonCommands.advanceCommanded(delta: 2)
        #expect(world.releasedActors.map(\.actor) == [.generated(1)])
        #expect(coordinator.effects?.active(on: .player).isEmpty == true)
    }

    /// Below the High level nobody sees it go.
    @Test func aSummonThatIsNotLoadedGoesAtOnce() throws {
        let coordinator = try makeCoordinator()
        world.loadsSummons = false
        Self.cast(Archetype.summon, on: .player, coordinator)
        for _ in 0 ..< 610 {
            _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        }
        #expect(world.releasedActors.map(\.actor) == [.generated(1)])
    }

    @Test func aLoadKeepsTheBond() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.summon, on: .player, coordinator)
        let bond = try #require(coordinator.commanded.first)
        #expect(world.bonds == [bond.actor: bond])

        coordinator.commanded = []
        coordinator.carriedSpells.noteEffectsRestored()
        #expect(coordinator.commanded == [bond])
        coordinator.summonCommands.advanceCommanded(delta: 0)
        #expect(world.rejoined == [bond])
    }

    @Test func aLoadSendsASummonWithNoEffectAway() throws {
        let coordinator = try makeCoordinator()
        let bond = CommandedActor(
            actor: .generated(4), caster: .player, kind: .summoned, holder: .player, sequence: 9
        )
        world.bonds = [bond.actor: bond]
        coordinator.carriedSpells.noteEffectsRestored()
        #expect(coordinator.commanded.isEmpty)
        #expect(world.releasedActors == [bond])
    }

    /// Without Twin Souls a second summon sends the first away and ends its effect.
    @Test func aSecondSummonReplacesTheFirst() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.summon, on: .player, coordinator)
        Self.cast(Archetype.summon, on: .player, coordinator)
        #expect(coordinator.commanded.map(\.actor) == [.generated(2)])
        coordinator.summonCommands.advanceCommanded(delta: 2)
        #expect(world.releasedActors.map(\.actor) == [.generated(1)])
        #expect(coordinator.effects?.active(on: .player).count == 1)
    }

    @Test func twinSoulsKeepsTwo() throws {
        let coordinator = try makeCoordinator()
        world.perkValues[.modCommandedActorLimit] = 2
        Self.cast(Archetype.summon, on: .player, coordinator)
        Self.cast(Archetype.summon, on: .player, coordinator)
        #expect(coordinator.commanded.count == 2)
        #expect(coordinator.controlPanels.commandedText.hasPrefix("Commanded: 2 of 2"))
        #expect(world.releasedActors.isEmpty)
    }

    /// Twin Souls tests the spell's keywords, so the limit is asked with the spell.
    @Test func theLimitIsAskedWithTheSummoningSpell() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.summon, on: .player, coordinator)
        #expect(world.perkSpells[.modCommandedActorLimit] == Self.spell)
    }

    /// "If the target is dead": a living target keeps nothing.
    @Test func onlyTheDeadRise() throws {
        let coordinator = try makeCoordinator()
        Self.cast(Archetype.reanimate, on: Self.victim, coordinator)
        #expect(coordinator.commanded.isEmpty)
        let victim = try #require(world.holders[Self.victim])
        #expect(coordinator.effects?.active(on: victim).isEmpty == true)

        world.dead = [Self.victim]
        Self.cast(Archetype.reanimate, on: Self.victim, coordinator)
        #expect(coordinator.commanded.map(\.kind) == [.reanimated])
        #expect(coordinator.reanimatedActors == [Self.victim])
        #expect(coordinator.commanded.first?.caster == .player)
    }

    /// A self-cast summon of radius 30 by a caster of radius 20 facing +Y lands
    /// 20 + 30 + 256 units ahead.
    @Test func aSelfCastSummonLandsPastBothRadiiAndHalfTheSearch() {
        let reach = SummonAim.reach(casterRadius: 20, summonRadius: 30, searchRadius: 512)
        let point = SummonAim.aheadPoint(feet: SIMD3(100, 0, 10), yaw: .pi / 2, reach: reach)
        let walled = SummonAim.standingPoint(
            from: .zero, toward: SIMD3(100, 0, 0), summonRadius: 30
        ) { _, _, _, _ in 40 }
        #expect(walled == SIMD3(40, 0, 0))
        #expect(abs(point.x - 100) < 1e-3)
        #expect(abs(point.y - 306) < 1e-3)
        #expect(point.z == 10)
    }

    /// The search takes the spot nearest the aim that is in reach, clear, and reachable.
    @Test func aSelfCastSummonTakesTheNearestFreeReachableSpot() {
        let spots: [SIMD3<Float>] = [SIMD3(300, 0, 0), SIMD3(200, 0, 0), SIMD3(100, 0, 0)]
        let spot = SummonAim.freeSpot(
            among: spots, from: .zero, reach: 250,
            accepts: { $0.x != 200 }
        )
        #expect(spot == SIMD3(100, 0, 0))
        #expect(SummonAim.freeSpot(
            among: spots, from: .zero, reach: 250, accepts: { _ in false }
        ) == nil)
        #expect(SummonAim.searchReach(casterRadius: 20, summonRadius: 30, searchRadius: 512)
            == 562)
        #expect(SummonAim.usesLargeActorPathing(summonRadius: 90, largeActorRadius: 80))
        #expect(!SummonAim.usesLargeActorPathing(summonRadius: 80, largeActorRadius: 80))
    }
}
