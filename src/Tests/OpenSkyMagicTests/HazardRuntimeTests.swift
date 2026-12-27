// The hazard runtime over synthetic specs: radius, target interval, lifetime,
// the player-only flag, the spawn limit, cell unload, and the placed-hazard rule.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import simd
import Testing

struct HazardRuntimeTests {
    static let fire = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x500)
    static let npc = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x700)
    static let cell = CellSceneLocation.interior(FormID(0x900))

    static func spec(
        radius: Float = 100,
        lifetime: Float = 0,
        interval: Float = 1,
        limit: UInt32 = 0,
        playerOnly: Bool = false
    ) -> HazardSpec {
        HazardSpec(
            hazard: fire,
            name: "FireHazard",
            spell: .plugin(name: "skyrim.esm", objectID: 0x600),
            radius: radius,
            lifetime: lifetime,
            targetInterval: interval,
            limit: limit,
            affectsPlayerOnly: playerOnly
        )
    }

    static func id(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: objectID)
    }

    static func actor(_ key: ReferenceKey, x: Float) -> MeleeTarget {
        MeleeTarget(key: key, feet: SIMD3(x, 0, 0))
    }

    @Test func anActorInsideASpawnedHazardIsHitOnEntryAndThenPerInterval() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(), id: Self.id(1), at: .zero, source: .spawned)
        let inside = [Self.actor(.player, x: 50)]
        #expect(runtime.step(0.1, candidates: inside).first?.targets.map(\.key) == [.player])
        #expect(runtime.step(0.5, candidates: inside).isEmpty)
        #expect(runtime.step(0.5, candidates: inside).first?.targets.map(\.key) == [.player])
    }

    @Test func onlyAStepThatHitsCountsAsATick() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(), id: Self.id(1), at: .zero, source: .spawned)
        let inside = [Self.actor(.player, x: 50)]
        _ = runtime.step(0.1, candidates: inside)
        _ = runtime.step(0.5, candidates: inside)
        _ = runtime.step(0.5, candidates: inside)
        #expect(runtime.active[Self.id(1)]?.tickCount == 2)
    }

    @Test func anActorOutsideTheRadiusIsNotHit() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(radius: 30), id: Self.id(1), at: .zero, source: .placed(Self.cell))
        #expect(runtime.step(0.1, candidates: [Self.actor(Self.npc, x: 200)]).isEmpty)
    }

    @Test func leavingAndReturningASpawnedHazardHitsAgainAtOnce() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(interval: 5), id: Self.id(1), at: .zero, source: .spawned)
        _ = runtime.step(0.1, candidates: [Self.actor(.player, x: 10)])
        _ = runtime.step(0.1, candidates: [])
        #expect(!runtime.step(0.1, candidates: [Self.actor(.player, x: 10)]).isEmpty)
    }

    @Test func playerOnlyHazardsSkipOtherActors() {
        var runtime = HazardRuntime()
        runtime.place(
            Self.spec(playerOnly: true), id: Self.id(1), at: .zero, source: .placed(Self.cell)
        )
        let hits = runtime.step(0.1, candidates: [
            Self.actor(Self.npc, x: 5), Self.actor(.player, x: 20)
        ])
        #expect(hits.first?.targets.map(\.key) == [.player])
    }

    @Test func aSpawnedHazardExpiresAtItsLifetime() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(lifetime: 2), id: Self.id(1), at: .zero, source: .spawned)
        _ = runtime.step(1.5, candidates: [])
        #expect(runtime.active[Self.id(1)]?.remainingLifetime == 0.5)
        _ = runtime.step(0.6, candidates: [])
        #expect(runtime.active.isEmpty)
    }

    @Test func aPlacedHazardIgnoresItsLifetime() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(lifetime: 1), id: Self.id(1), at: .zero, source: .placed(Self.cell))
        _ = runtime.step(5, candidates: [])
        #expect(runtime.active.count == 1)
    }

    @Test func theLimitDropsThePlayersOldestSpawn() {
        var runtime = HazardRuntime()
        for objectID in UInt32(1) ... 3 {
            runtime.place(
                Self.spec(limit: 2), id: Self.id(objectID), at: .zero, source: .spawned,
                creator: .player
            )
        }
        #expect(Set(runtime.active.keys) == [Self.id(2), Self.id(3)])
    }

    /// Only the player's hazards count toward the limit.
    @Test func anNPCsSpawnsHaveNoLimit() {
        var runtime = HazardRuntime()
        for objectID in UInt32(1) ... 3 {
            runtime.place(
                Self.spec(limit: 2), id: Self.id(objectID), at: .zero, source: .spawned,
                creator: Self.npc
            )
        }
        #expect(runtime.active.count == 3)
    }

    @Test func unloadingACellDropsOnlyItsHazards() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(), id: Self.id(1), at: .zero, source: .placed(Self.cell))
        runtime.place(Self.spec(), id: Self.id(2), at: .zero, source: .spawned)
        runtime.removeAll(placedIn: Self.cell)
        #expect(Array(runtime.active.keys) == [Self.id(2)])
    }

    /// A placed hazard tests on one clock: every actor inside at each interval, wherever
    /// it entered, and nobody between two tests.
    @Test func aPlacedHazardTestsEveryoneInsideOncePerInterval() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(), id: Self.id(1), at: .zero, source: .placed(Self.cell))
        let player = [Self.actor(.player, x: 50)]
        #expect(runtime.step(0.1, candidates: player).first?.targets.map(\.key) == [.player])
        let both = player + [Self.actor(Self.npc, x: 20)]
        #expect(runtime.step(0.5, candidates: both).isEmpty)
        #expect(runtime.step(0.5, candidates: both).first?.targets.map(\.key) == [
            Self.npc,
            .player
        ])
    }

    /// A placed hazard measures 3D distance to the feet, so an actor standing on a ledge
    /// above it is out of reach even when the ground distance is small.
    @Test func aPlacedHazardMeasuresThreeDimensionalDistance() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(radius: 100), id: Self.id(1), at: .zero, source: .placed(Self.cell))
        let above = MeleeTarget(key: .player, feet: SIMD3(30, 0, 150))
        #expect(runtime.step(0.1, candidates: [above]).isEmpty)
    }

    /// A target that already has the spell is skipped.
    @Test func aPlacedHazardSkipsAnActorThatHasTheSpell() {
        var runtime = HazardRuntime()
        runtime.place(Self.spec(), id: Self.id(1), at: .zero, source: .placed(Self.cell))
        let hits = runtime.step(
            0.1, candidates: [Self.actor(.player, x: 10), Self.actor(Self.npc, x: 20)],
            hasSpell: { actor, _ in actor == .player }
        )
        #expect(hits.first?.targets.map(\.key) == [Self.npc])
    }

    @MainActor
    @Test func aPlacedHazardCastsThroughATemporaryCaster() {
        let coordinator = HazardCoordinator()
        coordinator.load(
            [HazardPlacement(id: Self.id(1), spec: Self.spec(), position: .zero)], in: Self.cell
        )
        coordinator.spawn(HazardPlacement(id: Self.id(2), spec: Self.spec(), position: .zero))
        let hit = { (id: ReferenceKey) in HazardHit(hazard: id, spec: Self.spec(), targets: []) }
        #expect(coordinator.caster(of: hit(Self.id(1))) == Self.fire)
        #expect(coordinator.caster(of: hit(Self.id(2))) == Self.id(2))
    }

    /// The cause of the explosion that placed a hazard owns it and casts its spell.
    @MainActor
    @Test func theCreatorOfAHazardCastsItsSpell() {
        let coordinator = HazardCoordinator()
        var placement = HazardPlacement(id: Self.id(1), spec: Self.spec(), position: .zero)
        placement.creator = Self.npc
        coordinator.spawn(placement)
        #expect(coordinator.runtime.active[Self.id(1)]?.creator == Self.npc)
        var hazards = coordinator.runtime
        let hits = hazards.step(0.1, candidates: [Self.actor(.player, x: 50)])
        #expect(hits.map(\.creator) == [Self.npc])
        #expect(hits.map(coordinator.caster) == [Self.npc])
    }

    /// `SetActorCause` on a hazard makes that actor its caster.
    @MainActor
    @Test func theCauseSetOnAHazardCastsItsSpell() {
        let world = CauseHazardWorld()
        let coordinator = HazardCoordinator(world: world)
        let hit = HazardHit(hazard: Self.id(1), spec: Self.spec(), targets: [], creator: Self.npc)
        #expect(coordinator.caster(of: hit) == .player)
        withExtendedLifetime(world) {}
    }

    /// The flags `0x04` and `0x10` hold for a launched hazard too.
    @MainActor
    @Test func aLaunchedHazardDropsAndTurnsToItsSurface() {
        let world = CauseHazardWorld()
        let coordinator = HazardCoordinator(world: world)
        var spec = Self.spec()
        spec.dropsToGround = true
        spec.alignsToSurface = true
        var launch = HazardLaunch(creator: .player, area: 0, duration: 0)
        launch.surface = HazardSurface(normal: SIMD3(1, 0, 0))
        coordinator.spawn(HazardPlacement(
            id: Self.id(1), spec: spec, position: SIMD3(1, 2, 3), launch: launch
        ))
        #expect(coordinator.runtime.active[Self.id(1)]?.position == SIMD3(1, 2, -50))
        #expect(coordinator.runtime.active[Self.id(1)]?.rotation.columns.2 == SIMD3(1, 0, 0))
        coordinator.remove(Self.id(1))
        #expect(coordinator.runtime.active.isEmpty)
        withExtendedLifetime(world) {}
    }

    @Test func aZeroIntervalIsRaisedToTheMinimum() {
        #expect(Self.spec(interval: 0).targetInterval == HazardSpec.minimumInterval)
    }
}

@MainActor
private final class CauseHazardWorld: HazardWorld {
    func grounded(_ position: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(position.x, position.y, -50)
    }

    func hazardCause(of _: ReferenceKey) -> ReferenceKey? {
        .player
    }

    func hazardCandidates() -> [MeleeTarget] {
        []
    }

    func hazardPayload(spell _: ReferenceKey, hazard _: ReferenceKey) -> SpellPayload? {
        nil
    }

    func actor(_: ReferenceKey, hasSpell _: ReferenceKey) -> Bool {
        false
    }

    func applySpellHit(_: SpellHit) -> SpellHitReport {
        SpellHitReport()
    }
}

@MainActor
struct HazardRowTests {
    @Test func rowsShowLifetimeAndTheLastHit() {
        let coordinator = HazardCoordinator()
        coordinator.spawn(HazardPlacement(
            id: HazardRuntimeTests.id(1), spec: HazardRuntimeTests.spec(lifetime: 3),
            position: .zero
        ))
        #expect(coordinator.hazardRows == [TrapHazardRow(
            name: "FireHazard", remainingLifetime: 3, lastHitTargets: 0, lastHitEffects: 0
        )])
        #expect(TrapReadout.line(coordinator.hazardRows[0]) == "FireHazard: 3.0 s left, no hit yet")
    }
}
