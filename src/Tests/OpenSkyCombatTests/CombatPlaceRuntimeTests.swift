// The runtime's places around a target: two styled fighters book arcs that do not
// overlap, and a failed advance path leads to the surround.
// Rules: docs/skyrim/combat/movement.md.

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import simd
import Testing

@MainActor
struct CombatPlaceRuntimeTests {
    private static let opponent = CombatLoopFixture.opponent
    private static let second = CombatLoopFixture.second

    @Test func twoStyledFightersBookTwoPlacesAroundThePlayer() {
        let (runtime, world) = CombatLoopFixture.session()
        world.actors.append(.init(key: Self.second, feet: SIMD3(60, 10, 0), name: "Second"))
        world.weapons[Self.second] = world.weapons[Self.opponent]
        for key in [Self.opponent, Self.second] {
            var style = CombatStyleTuning.neutral
            style.offensiveMultiplier = 0
            world.styles[key] = style
            CombatLoopFixture.engage(runtime, world, key)
        }
        CombatLoopFixture.run(runtime, seconds: 1)
        let book = runtime.places[world.player.key]
        #expect(book?.arcs.count == 2)
        let first = runtime.placeDegrees(of: Self.opponent)
        let other = runtime.placeDegrees(of: Self.second)
        #expect(first != nil && other != nil && first != other)
        runtime.setHostility(.neutral, on: Self.second)
        runtime.parkBehavior(of: Self.second)
        CombatLoopFixture.run(runtime, seconds: 0.1)
        #expect(runtime.places[world.player.key]?.arcs.count == 1)
    }

    /// The group on the player: fighters that saw it in the last 5 s, within their own
    /// reach plus 512 units.
    @Test func aGroupFighterCountsWhileItSeesAndIsNear() {
        var fighter = CombatGroupFighter(feet: SIMD3(600, 0, 0), reach: 100, seenAt: 10)
        #expect(fighter.counts(against: .zero, now: 15))
        #expect(!fighter.counts(against: .zero, now: 15.1))
        fighter.feet.x = 613
        #expect(!fighter.counts(against: .zero, now: 10))
        fighter = CombatGroupFighter(feet: .zero, reach: 100, seenAt: nil)
        #expect(!fighter.counts(against: .zero, now: 0))
    }

    @Test func theLoopNotesEachFighterOfTheGroup() {
        let (runtime, world) = CombatLoopFixture.session()
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 0.5)
        #expect(runtime.groupFighters[Self.opponent]?.feet == CombatLoopFixture.closeFeet)
        #expect(runtime.groupFighters[Self.opponent]?.seenAt != nil)
    }

    /// The approach asks for one path; the new pace reaches the walk without another.
    @Test func aCloserFightersWalkGetsANewPace() {
        let (runtime, world) = CombatLoopFixture.session(feet: SIMD3(2000, 0, 0))
        world.styles[Self.opponent] = .neutral
        world.pathPoints[Self.opponent] = SIMD3(200, 0, 0)
        runtime.behaviorSettings.walkRadius = 256
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 1.5)
        let moves = world.moveRequests.count
        #expect(moves > 0)
        #expect(world.repaces.isEmpty)
        world.actors = [.init(key: Self.opponent, feet: SIMD3(350, 0, 0), name: "Opponent")]
        CombatLoopFixture.run(runtime, seconds: 0.4)
        #expect(world.repaces.map(\.pace) == [.fastWalk])
        #expect(world.moveRequests.count == moves)
    }

    @Test func aStyledFighterWithNoPathSurroundsOrCircles() {
        let (runtime, world) = CombatLoopFixture.session(feet: SIMD3(2000, 0, 0))
        world.styles[Self.opponent] = .neutral
        world.movementSucceeds = false
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 3)
        #expect((runtime.behaviors[Self.opponent]?.closeMoveCount ?? 0) >= 1)
    }
}
