// A searching group through the fight's own loop: its points, its members' steps, and the
// look behind a door (docs/skyrim/combat/search.md).

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CombatSearchTests {
    private typealias Fixture = CombatLoopFixture
    private static let member = Fixture.opponent
    private static let lastPlace = SIMD3<Float>(2000, 0, 0)

    /// A group that lost the player 2,000 units ahead of its one member.
    private static func search(
        wasSeen: Bool = true
    ) -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session(feet: .zero)
        world.player = MeleeAttacker(key: .player, feet: [9000, 0, 0], facing: 0)
        world.turnsActors = true
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 0.1)
        var record = CombatTargetRecord()
        record.phase = .lost
        record.lastKnown = lastPlace
        record.lastKnownAge = 1
        record.wasSeen = wasSeen
        world.groups.records[.player] = record
        world.stopCombatMovement(of: member)
        Fixture.run(runtime, seconds: 0.1)
        return (runtime, world)
    }

    private static func group(_ runtime: CombatLoopRuntime) throws -> CombatGroup {
        try #require(runtime.groups.group(of: member))
    }

    @Test func theLastKnownPlaceIsTheFirstPoint() throws {
        let (runtime, _) = Self.search()
        let group = try Self.group(runtime)
        #expect(group.isSearching)
        #expect(group.searchPoints.points.map(\.place) == [Self.lastPlace])
        #expect(try #require(group.searchPoints.points.first).secondsLeft > 39)
        let unseen = try Self.group(Self.search(wasSeen: false).runtime)
        #expect(try #require(unseen.searchPoints.points.first).secondsLeft <= 15)
    }

    @Test func aHitReplacesTheLastKnownPlace() throws {
        let (runtime, world) = Fixture.session(feet: .zero)
        world.player = MeleeAttacker(key: .player, feet: [1500, 0, 0], facing: 0)
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 0.1)
        runtime.noteHit(on: Self.member, by: .player)
        var record = CombatTargetRecord()
        record.phase = .lost
        record.lastKnown = Self.lastPlace
        record.lastKnownAge = 1
        world.groups.records[.player] = record
        Fixture.run(runtime, seconds: 0.1)
        let points = try Self.group(runtime).searchPoints.points
        #expect(points.map(\.place) == [[1500, 0, 0]])
    }

    @Test func aMemberWaitsAndThenJogsToThePoint() {
        let (runtime, world) = Self.search()
        let before = world.walks.count
        Fixture.run(runtime, seconds: 0.5)
        #expect(world.walks.count == before)
        Fixture.run(runtime, seconds: 1)
        #expect(world.walks.last?.walk.goal == Self.lastPlace)
        #expect(world.walks.last?.walk.pace == .jog)
    }

    @Test func aPointInReachIsCheckedByATurn() throws {
        let (runtime, world) = Self.search()
        world.search.hasClearWalks = true
        world.actors[0] = CombatActorObservation(
            key: Self.member, feet: Self.lastPlace - [400, 0, 0], name: "Searcher"
        )
        let before = world.walks.count
        Fixture.run(runtime, seconds: 1.5)
        #expect(world.walks.count == before)
        #expect(try Self.group(runtime).searchPoints.isEmpty)
    }

    @Test func aWalkEndsOnceThePointIsInReach() throws {
        let (runtime, world) = Self.search()
        Fixture.run(runtime, seconds: 1.5)
        world.search.hasClearWalks = true
        world.actors[0] = CombatActorObservation(
            key: Self.member, feet: Self.lastPlace - [500, 0, 0], name: "Searcher"
        )
        Fixture.run(runtime, seconds: 1)
        #expect(try !Self.group(runtime).searchPoints.isEmpty, "the first test comes after 2 s")
        Fixture.run(runtime, seconds: 1)
        #expect(try Self.group(runtime).searchPoints.isEmpty)
        #expect(world.pathPoints[Self.member] == nil)
    }

    @Test func withoutAPointAMemberLooksAtAnUnseenPart() throws {
        let (runtime, world) = Self.search()
        // Behind the member, so nobody sees it from here.
        let tile = NavigationSearchTile(
            id: NavigationTriangleID(navmesh: FormID(1), triangle: 0), centre: [1200, 0, 0],
            openEdges: 1
        )
        world.search.ground = [tile]
        world.actors[0] = CombatActorObservation(
            key: Self.member, feet: [1900, 0, 0],
            heading: CombatActorObservation.heading(fromYaw: 0), name: "Searcher"
        )
        let id = try Self.group(runtime).id
        runtime.groups[id]?.searchPoints.check(Self.lastPlace)
        runtime.groups[id]?.search?.untilArea = 0
        runtime.groups[id]?.search?.map = nil
        Fixture.run(runtime, seconds: 1.2)
        #expect(world.walks.last?.walk.goal == tile.centre)
        #expect(world.walks.last?.walk.pace == .fastWalk)
        guard case .look = runtime.searchers[Self.member]?.task else {
            Issue.record("the member does not look at the part")
            return
        }
    }

    @Test func aMemberFadesOutBehindADoorAndComesBack() throws {
        let (runtime, world) = Self.search()
        let door = CombatSearchDoor(
            key: .generated(90), place: [2100, 0, 0], standing: [2050, 0, 0]
        )
        world.search.loadDoors = [door]
        world.search.hasClearWalks = true
        world.actors[0] = CombatActorObservation(
            key: Self.member, feet: Self.lastPlace, name: "Searcher"
        )
        Fixture.run(runtime, seconds: 1.5)
        #expect(world.walks.last?.walk.goal == door.standing)
        #expect(world.walks.last?.walk.searchLimit == 512)
        #expect(try Self.group(runtime).search?.takenDoors == [door.key])
        world.pathPoints[Self.member] = nil
        Fixture.run(runtime, seconds: 0.5)
        #expect(world.search.fades == [Self.member])
        #expect(world.search.returns.isEmpty)
        Fixture.run(runtime, seconds: 3)
        #expect(world.search.returns == [Self.member])
        #expect(world.search.fades.count == 1, "nobody looks there again")
    }

    /// The end of the search brings a member back that is out of sight.
    @Test func aFoundTargetEndsTheSearch() throws {
        let (runtime, world) = Self.search()
        runtime.searchers[Self.member]?.task = .door(CombatSearchDoorLook(
            door: CombatSearchDoor(key: .generated(90), place: .zero, standing: .zero),
            isAtDoor: true, goneSeconds: 1
        ))
        world.groups.records[.player] = .noticed(at: [9000, 0, 0])
        Fixture.run(runtime, seconds: 0.1)
        #expect(world.search.returns == [Self.member])
        #expect(runtime.searchers.isEmpty)
        #expect(try Self.group(runtime).searchPoints.isEmpty)
        #expect(try Self.group(runtime).search == nil)
    }
}
