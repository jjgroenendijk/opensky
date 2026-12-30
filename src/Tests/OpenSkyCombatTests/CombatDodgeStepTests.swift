// A fighter in the combat loop steps aside from a shot, or stands still for it
// (docs/skyrim/ai/danger-avoidance.md#dodging).

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct CombatDodgeStepTests {
    private static let foe = CombatLoopFixture.opponent
    private static let start = SIMD3<Float>(2000, 0, 0)
    private static let step = CombatLoopRuntime.fixedStepSeconds

    private let runtime: CombatLoopRuntime
    private let world: FakeCombatWorld

    /// A fighter 2000 units from the player that faces the player and always dodges.
    init() {
        (runtime, world) = CombatLoopFixture.session(feet: Self.start)
        world.actors = [CombatActorObservation(
            key: Self.foe, feet: Self.start,
            heading: CombatActorObservation.heading(fromYaw: .pi), name: "Opponent"
        )]
        var style = CombatStyleTuning.neutral
        style.avoidThreatChance = 1
        world.styles[Self.foe] = style
        world.sideSpeeds[Self.foe] = CombatSideSpeeds(left: 370, right: 370)
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 0.3)
    }

    private func shot(
        from offset: SIMD3<Float>, velocity: SIMD3<Float>, by source: ReferenceKey = .player
    ) -> DangerThreat {
        DangerThreat(
            id: .shot(1), source: source, position: Self.start + offset + SIMD3(0, 0, 64),
            velocity: velocity, damage: 20, radius: 0
        )
    }

    private var watch: CombatDangerWatch {
        runtime.dangerWatches[Self.foe] ?? CombatDangerWatch()
    }

    private func shootAtTheFighter(by source: ReferenceKey = .player) {
        world.dangerThreats = [
            shot(from: SIMD3(-600, 0, 0), velocity: SIMD3(1000, 0, 0), by: source)
        ]
        CombatLoopFixture.run(runtime, seconds: 0.3)
    }

    @Test func aFighterRunsSidewaysOutOfTheLine() throws {
        shootAtTheFighter()
        #expect(watch.dodgeCount == 1)
        let walk = try #require(world.walks.last)
        #expect(walk.walk.pace == .run)
        #expect(abs(walk.walk.goal.x - Self.start.x) < 0.01)
        #expect(abs(walk.walk.goal.y) > 64)
        #expect(runtime.isDodging(Self.foe))
        #expect(watch.dodgeSeconds > 0)
        // The walk arrives, and the same shot gives no second roll.
        world.place(Self.foe, at: walk.walk.goal)
        CombatLoopFixture.run(runtime, seconds: 0.5)
        #expect(!runtime.isDodging(Self.foe))
        #expect(watch.dodgeSeconds == 0)
        #expect(watch.dodgeCount == 1)
    }

    @Test func aStaggerEndsTheSidestep() {
        shootAtTheFighter()
        #expect(runtime.isDodging(Self.foe))
        runtime.updateBehavior(of: Self.foe) { $0.stagger() }
        CombatLoopFixture.run(runtime, seconds: Self.step * 2)
        #expect(!runtime.isDodging(Self.foe))
    }

    @Test func theOwnShotIsNoDanger() {
        shootAtTheFighter(by: Self.foe)
        #expect(watch.score == 0)
        #expect(watch.dodgeCount == 0)
    }

    @Test func noChanceNoSideSpeedAndNoFreeWayMeanNoDodge() {
        world.styles[Self.foe]?.avoidThreatChance = 0
        shootAtTheFighter()
        #expect(watch.score == 0.2)
        #expect(watch.dodgeCount == 0)
        world.styles[Self.foe]?.avoidThreatChance = 1
        world.straightWays = { _, _ in .refused }
        renewTheShot()
        #expect(watch.dodgeCount == 0)
        world.straightWays = { _, _ in .free }
        world.walksSideways = false
        renewTheShot()
        #expect(watch.dodgeCount == 0)
        world.walksSideways = true
        renewTheShot()
        #expect(watch.dodgeCount == 1)
    }

    /// A shot that left the list counts as new when it comes back.
    private func renewTheShot() {
        world.dangerThreats = []
        CombatLoopFixture.run(runtime, seconds: 0.3)
        shootAtTheFighter()
    }

    /// The shot crosses the way ahead, so a fighter that stands for a second is safe.
    @Test func aWalkerStandsStillForAShotThatCrossesItsWay() {
        let goal = SIMD3<Float>(500, 0, 0)
        var feet = Self.start
        func walk(steps: Int) {
            for _ in 0 ..< steps {
                feet.x -= 300 * Self.step
                world.place(Self.foe, at: feet)
                world.pathPoints[Self.foe] = goal
                CombatLoopFixture.run(runtime, seconds: Self.step)
            }
        }
        walk(steps: 20)
        world.dangerThreats = [DangerThreat(
            id: .shot(1), source: .player, position: feet + SIMD3(-450, -300, 64),
            velocity: SIMD3(600, 600, 0), damage: 20, radius: 0
        )]
        let stops = world.stopRequests.count
        walk(steps: 10)
        while world.stopRequests.count == stops, feet.x > 1000 {
            walk(steps: 1)
        }
        #expect(watch.standCount == 1)
        #expect(watch.dodgeCount == 0)
        world.pathPoints[Self.foe] = nil
        let walks = world.walks.count
        CombatLoopFixture.run(runtime, seconds: 0.8)
        #expect(world.walks.count == walks, "it stands")
        CombatLoopFixture.run(runtime, seconds: 0.3)
        #expect(world.walks.dropFirst(walks).first?.walk.goal == goal)
    }
}
