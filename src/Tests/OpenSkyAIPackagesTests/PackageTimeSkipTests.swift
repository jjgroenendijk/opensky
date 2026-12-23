// The rest, the fast travel, and the arrival as the package coordinator runs them
// (docs/skyrim/actors/unloaded-actors.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageTimeSkipTests {
    private typealias Fixture = OffscreenScheduleTests
    private static let near = PackageRuntimeFixture.key(0x500)
    private static let far = PackageRuntimeFixture.key(0x501)

    private static func actor(_ key: ReferenceKey) -> OffscreenActor {
        OffscreenActor(key: key, base: FormID(0x600), place: Fixture.house)
    }

    private static func pass(
        _ coordinator: PackageCoordinator, _ world: FakePackageWorld, steps: Int
    ) {
        for _ in 0 ..< steps {
            let now = world.packageClock?.totalGameSeconds ?? 0
            world.packageClock = GameClock(totalGameSeconds: now + 900)
            coordinator.passRestStep(gameSeconds: 900)
        }
    }

    /// A Middle-low actor updates at each step, a Low one at each full hour.
    @Test func eachLevelUpdatesInItsOwnStepsOfARest() throws {
        let (coordinator, world) = try Fixture.coordinator(packages: [0x101])
        world.offscreenActorList = [Self.actor(Self.near), Self.actor(Self.far)]
        world.offscreenMiddleLow = [Self.near]
        coordinator.advance()
        let start = world.packageClock?.totalGameSeconds ?? 0
        func updates() -> [Double?] {
            [Self.near, Self.far].map { actor in
                coordinator.offscreen.steps[actor].map { $0.gameSeconds - start }
            }
        }
        coordinator.beginRest()
        Self.pass(coordinator, world, steps: 3)
        #expect(updates() == [2700, 0])
        #expect(world.skippedWalks == [900, 900, 900])
        world.offscreenMiddleLow = []
        Self.pass(coordinator, world, steps: 1)
        #expect(updates() == [3600, 3600])
        #expect(coordinator.offscreen.levels[Self.near] == .middleLow, "it keeps its level")
        #expect(world.respawnPasses.count == 1, "nobody comes back in a rest")
        coordinator.endRest()
        coordinator.advance()
        #expect(coordinator.offscreen.levels[Self.near] == .low)
        #expect(world.respawnPasses.count == 2)
    }

    /// Without a time budget, every path is there for the next step.
    @Test func aRestTakesAnActorToItsPlace() throws {
        let (coordinator, world) = try Fixture.coordinator(packages: [0x102])
        world.offscreenActorList = [Self.actor(Self.near), Self.actor(Self.far)]
        world.offscreenMiddleLow = [Self.near, Self.far]
        coordinator.beginRest()
        Self.pass(coordinator, world, steps: 1)
        #expect(world.offscreenPathGoals.count == 2)
        #expect(world.offscreenMoves.isEmpty)
        Self.pass(coordinator, world, steps: 1)
        #expect(world.offscreenMoves.map(\.actor) == [Self.near, Self.far])
        #expect(world.offscreenMoves.allSatisfy { $0.place == FakePackageWorld.stall })
    }

    @Test func aFastTravelUpdatesEveryLevelOnce() throws {
        let (coordinator, world) = try Fixture.coordinator(packages: [0x101])
        world.offscreenActorList = [Self.actor(Self.near), Self.actor(Self.far)]
        world.offscreenMiddleLow = [Self.near]
        coordinator.passTravel(seconds: 30)
        #expect(world.skippedWalks == [30])
        #expect(coordinator.offscreen.steps.count == 2)
        world.packageClock = nil
        coordinator.passTravel(seconds: 30)
        #expect(coordinator.offscreen.steps.count == 2)
    }

    // MARK: - Must Complete

    /// Two "Must Complete" packages that start at 09:15 and 09:30, before the present one.
    private static func punctual() throws -> (PackageCoordinator, FakePackageWorld) {
        func travel(_ id: UInt32, _ minute: Int8, to place: UInt32) throws -> Package {
            try PackageRuntimeFixture.package(
                id: id, schedule: Package.Schedule(
                    month: -1, dayOfWeek: -1, date: 0, hour: 9, minute: minute,
                    durationMinutes: 5
                ),
                procedureNames: ["Travel"],
                dataInputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                    Package.Location(rawKind: 0, value: place, radius: 0)
                ))],
                flags: .mustComplete
            )
        }
        let world = FakePackageWorld()
        world.offscreenPlaces = [
            0x701: OffscreenBench.outside(100), 0x702: OffscreenBench.outside(200)
        ]
        world.packageClock = GameClock(hour: 9)
        let base = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x202, 0x201, 0x101])
        return try (PackageCoordinator(world: world, data: PackageSessionData(
            store: PackageStore(
                packages: [
                    PackageRuntimeFixture.package(id: 0x101), travel(0x201, 15, to: 0x701),
                    travel(0x202, 30, to: 0x702)
                ],
                actorTemplates: ActorTemplateResolver(actors: [0x600: base], leveledActors: [:])
            ), conditionFunctions: .standard
        )), world)
    }

    /// The last one wins. The actor then runs the package of the hour.
    @Test func aLowActorStartsAtThePackageItMissed() throws {
        let (coordinator, world) = try Self.punctual()
        world.offscreenActorList = [Self.actor(Self.far)]
        coordinator.beginRest()
        Self.pass(coordinator, world, steps: 3)
        #expect(world.offscreenMoves.isEmpty)
        Self.pass(coordinator, world, steps: 1)
        #expect(world.offscreenMoves.map(\.place.point.x) == [200])
        #expect(coordinator.offscreen.steps[Self.far]?.package == FormID(0x101))
        Self.pass(coordinator, world, steps: 4)
        #expect(world.offscreenMoves.count == 1, "neither starts in the second hour")
    }

    @Test func aMiddleLowActorAndAShortTripStartNowhereElse() throws {
        let (coordinator, world) = try Self.punctual()
        world.offscreenActorList = [Self.actor(Self.near)]
        world.packageClock = GameClock(hour: 10)
        coordinator.passTravel(seconds: 900)
        #expect(world.offscreenMoves.isEmpty)
        world.offscreenMiddleLow = [Self.near]
        coordinator.offscreen.levels = [:]
        coordinator.passTravel(seconds: 1000)
        #expect(world.offscreenMoves.isEmpty)
        world.offscreenMiddleLow = []
        coordinator.offscreen.levels = [:]
        coordinator.passTravel(seconds: 1000)
        #expect(world.offscreenMoves.map(\.place.point.x) == [200])
    }
}

@MainActor
struct PackageArrivalTests {
    private static let actor = PackageRuntimeFixture.key(0x501)

    /// One loaded actor whose package has `radius` around its centre, 0x700.
    private static func bench(
        _ procedure: String, radius: Int32, kind: Int32 = 0
    ) throws -> (PackageCoordinator, FakePackageWorld) {
        let package = try PackageRuntimeFixture.package(
            id: 0x201, procedureNames: [procedure],
            dataInputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: kind, value: 0x700, radius: radius)
            ))]
        )
        let base = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x201])
        let world = FakePackageWorld()
        world.placeRadius = radius
        world.feet = FakePackageWorld.place + SIMD3(100, 0, 0)
        world.residents = try [PackageRuntimeFixture.residentActor(0x501, base: 0x600)]
        world.arrivesOnNavmesh = true
        var place = OffscreenBench.outside(FakePackageWorld.place.x)
        place.radius = kind == 1 ? OffscreenPlace.wholeCell : Float(radius)
        world.offscreenPlaces = [0x700: place]
        world.offscreenActorList = [
            OffscreenActor(
                key: actor, base: FormID(0x600), place: OffscreenBench.outside(world.feet.x)
            )
        ]
        return (PackageCoordinator(world: world, data: PackageSessionData(
            store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [0x600: base], leveledActors: [:])
            ), conditionFunctions: .standard
        )), world)
    }

    private static func spread(
        _ procedure: String, radius: Int32, kind: Int32 = 0
    ) throws -> NavigationSpread? {
        let (coordinator, world) = try bench(procedure, radius: radius, kind: kind)
        coordinator.advance()
        #expect(world.navmeshPlacements.map(\.actor) == [actor])
        coordinator.advance()
        #expect(world.navmeshPlacements.count == 1, "an actor arrives once")
        return world.navmeshPlacements.first?.spread
    }

    @Test func onlyAWideTravelASandboxAndACellSpreadTheirActors() throws {
        let center = FakePackageWorld.place
        #expect(try Self.spread("Travel", radius: 200) == nil)
        #expect(
            try Self.spread("Travel", radius: 500)
                == NavigationSpread(center: center, radius: 500)
        )
        #expect(
            try Self.spread("Sandbox", radius: 150)
                == NavigationSpread(center: center, radius: 150, triesPreferred: true)
        )
        #expect(try Self.spread("Sandbox", radius: 50) == nil, "it stands outside")
        #expect(try Self.spread("Travel", radius: 0, kind: 1)?.radius == 5000)
    }

    @Test func aSeatedAFlyingAndAFallenActorKeepTheirPlace() throws {
        let changes: [(FakePackageWorld) -> Void] = [
            { $0.flies = true }, { $0.activity = .fighting }
        ]
        for change in changes {
            let (coordinator, world) = try Self.bench("Travel", radius: 500)
            change(world)
            coordinator.advance()
            #expect(world.navmeshPlacements.isEmpty)
        }
    }

    /// The walk to the place starts again from the new point.
    @Test func anActorOnItsWayWalksOnFromItsNewPlace() throws {
        let (coordinator, world) = try Self.bench("Travel", radius: 0)
        coordinator.advance()
        #expect(world.moves.count == 2)
        #expect(world.moves.first == world.moves.last)
    }

    @Test func theEndOfARestPlacesEveryLoadedActorAgain() throws {
        let (coordinator, world) = try Self.bench("Sandbox", radius: 500)
        coordinator.advance()
        coordinator.advance()
        #expect(world.navmeshPlacements.count == 1)
        coordinator.endRest()
        coordinator.advance()
        #expect(world.navmeshPlacements.map(\.actor) == [Self.actor, Self.actor])
        coordinator.advance()
        #expect(world.navmeshPlacements.count == 2)
    }

    /// A save keeps its places. A new game spreads actors by a rule of its own, and an actor
    /// with an exact place stands there already.
    @Test func aLoadedSavePlacesNobodyAndANewGameSpreads() throws {
        let (loaded, world) = try Self.bench("Sandbox", radius: 500)
        loaded.sessionReplaced()
        loaded.advance()
        #expect(world.navmeshPlacements.isEmpty)
        loaded.advance()
        #expect(world.navmeshPlacements.isEmpty)

        for (radius, count) in [(Int32(500), 1), (0, 0)] {
            let (game, world) = try Self.bench("Travel", radius: radius)
            game.sessionReplaced()
            game.placeActorsAtPackagePlaces()
            game.advance()
            #expect(world.navmeshPlacements.count == count)
            #expect(world.navmeshPlacements.allSatisfy { $0.spread?.startsGame == true })
        }
    }
}
