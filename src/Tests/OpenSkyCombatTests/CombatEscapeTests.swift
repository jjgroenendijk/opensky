// A flight through the fight's own loop: the steps in their order, the hiding, and the way
// through a door (docs/skyrim/combat/fleeing.md#the-flight-in-a-fight).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CombatEscapeTests {
    private typealias Fixture = CombatLoopFixture
    private static let coward = Fixture.opponent
    private static let friend = Fixture.second
    private static let door = CombatSearchDoor(
        key: .generated(9), place: [900, 0, 0], standing: [850, 0, 0]
    )

    /// A Cowardly actor that fights the player, before its first flee step.
    private static func session() -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session(feet: [600, 0, 0])
        world.confidences[coward] = 0
        world.aggressions[coward] = 1
        Fixture.engage(runtime, world)
        return (runtime, world)
    }

    private static func farGround(_ centre: SIMD3<Float>) -> NavigationSearchTile {
        NavigationSearchTile(
            id: NavigationTriangleID(navmesh: FormID(77), triangle: 0), centre: centre,
            openEdges: 1
        )
    }

    private static func task(_ runtime: CombatLoopRuntime) -> String? {
        runtime.escapes[coward]?.taskName
    }

    @Test func theFirstStepRunsToAnAllyThatStillFights() {
        let (runtime, world) = Self.session()
        world.actors.append(
            CombatActorObservation(key: Self.friend, feet: [2600, 0, 0], name: "Friend")
        )
        world.confidences[Self.friend] = 3
        world.assistPairs.insert(CombatFoePair(observer: Self.friend, target: Self.coward))
        world.flight.loadDoors = [Self.door]
        Fixture.run(runtime, seconds: 0.2)
        #expect(Self.task(runtime) == "runToAlly")
        let walk = world.walks.last { $0.key == Self.coward }?.walk
        #expect(walk?.goal == [2600, 0, 0])
        #expect(walk?.pace == .run)
        #expect(walk?.avoids.count == 1)
        #expect(world.flight.lines == [Self.coward])
    }

    @Test func withoutAWayOutItHidesAndFacesItsFoe() {
        let (runtime, world) = Self.session()
        Fixture.run(runtime, seconds: 0.2)
        #expect(Self.task(runtime) == "hide")
        #expect(world.turns[Self.coward] == world.player.feet)
        #expect(runtime.phase(of: Self.coward) == .fleeing)
        #expect(runtime.groupReadouts.first?.escapes == [Self.coward: "hide"])
    }

    @Test func aFarPlaceIsRunToAndABlowEndsTheHiding() {
        let (runtime, world) = Self.session()
        world.search.ground = [Self.farGround([7000, 0, 0])]
        Fixture.run(runtime, seconds: 0.2)
        #expect(Self.task(runtime) == "runToFarPlace")
        #expect(world.search.hunts.last?.takesNearest == true)

        world.stopCombatMovement(of: Self.coward)
        Fixture.run(runtime, seconds: 0.1)
        #expect(Self.task(runtime) == "hide")
        world.search.ground = []
        runtime.nerves[Self.coward]?.attackedAt = runtime.stepSeconds + 0.01
        world.search.ground = [Self.farGround([8000, 0, 0])]
        Fixture.run(runtime, seconds: 1.2)
        #expect(Self.task(runtime) == "runToFarPlace")
    }

    /// The door has a chance of 33% at each try, so the test sets the task itself.
    @Test func anActorThroughADoorKeepsItsGroupUntilTheTargetIsGone() {
        let (runtime, world) = Self.session()
        Fixture.run(runtime, seconds: 0.2)
        world.stopCombatMovement(of: Self.coward)
        runtime.escapes[Self.coward]?.task = .run(.door(Self.door))
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
        #expect(world.flight.left.map(\.door) == [Self.door.key])
        #expect(Self.task(runtime) == "passDoor")

        world.actors = []
        Fixture.run(runtime, seconds: 0.1)
        #expect(runtime.fleesInFight(Self.coward))
        #expect(runtime.fledDoors[Self.coward]?.door == Self.door.key)
        #expect(runtime.groups.group(of: Self.coward) != nil)
    }

    @Test func aDoorThatIsLockedMakesItHide() {
        let (runtime, world) = Self.session()
        world.flight.mayLeave = false
        Fixture.run(runtime, seconds: 0.2)
        world.stopCombatMovement(of: Self.coward)
        runtime.escapes[Self.coward]?.task = .run(.door(Self.door))
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
        #expect(Self.task(runtime) == "hide")
    }

    @Test func aTargetInAnotherPlaceStopsEveryStep() {
        let (runtime, world) = Self.session()
        world.search.ground = [Self.farGround([7000, 0, 0])]
        var elsewhere = CombatTargetPlace()
        elsewhere.isElsewhere = true
        world.groups.places[.player] = elsewhere
        Fixture.run(runtime, seconds: 0.2)
        #expect(Self.task(runtime) == "hide")
    }
}
