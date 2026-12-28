// An actor of a cell that is not loaded goes on with its package after a load: at the same step,
// on the same walk, with no new begin. Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct OffscreenResumeTests {
    private typealias Schedule = OffscreenScheduleTests

    private static let actor = Schedule.actor

    private static func hall(_ x: Float) -> OffscreenPlace {
        var place = Schedule.house
        place.point.x = x
        return place
    }

    /// An actor that walks 2000 units through a hall, 300 at each update.
    private static func walker() throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try Schedule.coordinator(packages: [0x102])
        var goal = hall(2000)
        goal.reference = PackagePlaceReference(
            key: PackageRuntimeFixture.key(0x700), kind: .furniture, endHeading: 1
        )
        world.offscreenPlaces = [0x700: goal]
        world.offscreenActorList = [
            OffscreenActor(key: actor, base: FormID(0x600), place: hall(0))
        ]
        return (coordinator, world)
    }

    private static func load(
        _ saved: [ReferenceKey: SavedPackageRun], at x: Float, gameSeconds: Double
    ) throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try walker()
        world.offscreenActorList[0].place = hall(x)
        world.packageClock = GameClock(totalGameSeconds: gameSeconds)
        coordinator.sessionReplaced()
        coordinator.resumeRuns(saved)
        return (coordinator, world)
    }

    /// The saved run of an actor that walked its first 300 units, and the game second.
    private static func savedOnTheWay() throws -> (SavedPackageRun, Double) {
        let (coordinator, world) = try walker()
        coordinator.advance()
        Schedule.update(coordinator, world)
        #expect(world.offscreenMoves.map(\.place.point.x) == [300])
        let saved = try #require(coordinator.savedRuns()[actor])
        return try (saved, #require(world.packageClock).totalGameSeconds)
    }

    @Test func aWalkGoesOnAlongItsPath() throws {
        let (saved, now) = try Self.savedOnTheWay()
        let away = try #require(saved.unloaded)
        #expect(away.start.point.x == 0)
        #expect(away.updatedAt == now)
        #expect(away.walk?.goal.reference?.endHeading == 1)
        #expect(away.walk?.points.count == 1)

        let (coordinator, world) = try Self.load([Self.actor: saved], at: 300, gameSeconds: now)
        #expect(coordinator.savedRuns() == [Self.actor: saved])
        coordinator.advance()
        #expect(world.offscreenMoves.isEmpty, "no time passed since the save")
        #expect(coordinator.savedRuns() == [Self.actor: saved])
        #expect(coordinator.waitingRuns.isEmpty)
        Schedule.update(coordinator, world)
        #expect(world.offscreenMoves.map(\.place.point.x) == [600])
        #expect(world.offscreenPathGoals.isEmpty)
        #expect(world.scriptEvents.isEmpty, "the package goes on, so it does not begin")
    }

    /// The first update asks for the path that a save has not, and walks at once.
    @Test func aSearchThatHadNotRunIsAskedAgain() throws {
        var (saved, now) = try Self.savedOnTheWay()
        let away = try #require(saved.unloaded)
        let walk = try #require(away.walk)
        saved.unloaded = SavedUnloadedRun(
            start: away.start,
            walk: SavedPackageWalk(goal: walk.goal, radius: walk.radius, points: []),
            updatedAt: now, runs: true
        )
        now += 60
        let (coordinator, world) = try Self.load([Self.actor: saved], at: 300, gameSeconds: now)
        coordinator.advance()
        #expect(world.offscreenPathGoals.map(\.point.x) == [2000])
        #expect(world.offscreenMoves.map(\.place.point.x) == [1200], "it still runs")
    }

    /// The replaced world has the actor in a loaded cell for one more frame.
    @Test func theLoadedActorOfTheOldWorldDoesNotChangeTheWalk() throws {
        let (saved, now) = try Self.savedOnTheWay()
        let (coordinator, world) = try Self.walker()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        world.offscreenActorList[0].place = Self.hall(300)
        world.packageClock = GameClock(totalGameSeconds: now)
        coordinator.sessionReplaced()
        coordinator.resumeRuns([Self.actor: saved])
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions.isEmpty)
        #expect(coordinator.waitingRuns[Self.actor] == saved)
        world.residents = []
        Schedule.update(coordinator, world)
        #expect(world.offscreenMoves.last?.place.point.x == 600)
        #expect(coordinator.savedRuns()[Self.actor]?.unloaded?.start == saved.unloaded?.start)
        #expect(coordinator.waitingRuns.isEmpty)
    }

    /// The cell of an actor can come some frames after the save. Until then it is not unloaded.
    @Test func nobodyWalksWhileALoadingScreenCoversTheCellsToCome() throws {
        let (saved, now) = try Self.savedOnTheWay()
        let (coordinator, world) = try Self.load(
            [Self.actor: saved], at: 300, gameSeconds: now + 60
        )
        world.isWorldCovered = true
        coordinator.advance(by: 0.1)
        #expect(world.offscreenMoves.isEmpty)
        #expect(coordinator.waitingRuns[Self.actor] == saved)
        #expect(coordinator.instantEntries.awaitsSession)
        world.isWorldCovered = false
        coordinator.advance(by: 0.1)
        #expect(world.offscreenMoves.count == 1)
        #expect(!coordinator.instantEntries.awaitsSession, "nobody stands where the player is")
    }

    /// A later loading screen, as of a door, stops no walk.
    @Test func aLoadingScreenOfADoorStopsNoWalk() throws {
        let (saved, now) = try Self.savedOnTheWay()
        let (coordinator, world) = try Self.load([Self.actor: saved], at: 300, gameSeconds: now)
        coordinator.advance(by: 0.1)
        world.isWorldCovered = true
        Schedule.update(coordinator, world)
        #expect(world.offscreenMoves.map(\.place.point.x) == [600])
    }

    /// The walk of a loaded actor ends with its cell, and it goes on from where it was.
    @Test func aWalkerWhoseCellUnloadsGoesOnFromWhereItWas() throws {
        let (coordinator, world) = try Self.walker()
        world.spaces[Self.actor] = Self.hall(0).space
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        #expect(world.stoodArrivals == [Self.actor])
        world.walkedTo[Self.actor] = SIMD3(700, 0, 0)
        world.residents = []
        coordinator.advance(by: 0.1)
        #expect(world.offscreenMoves.first?.place.point.x == 700)
    }

    /// A script put it in another cell in the same moment, and that place stays.
    @Test func aWalkerThatWasSentElsewhereStaysThere() throws {
        let (coordinator, world) = try Self.walker()
        world.spaces[Self.actor] = FakePackageWorld.stall.space
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        world.walkedTo[Self.actor] = SIMD3(700, 0, 0)
        world.residents = []
        coordinator.advance(by: 0.1)
        #expect(!world.offscreenMoves.contains { $0.place.point.x == 700 })
    }

    /// A changed plugin can break a path.
    @Test func aPathThatNoLongerConnectsIsAskedAgain() throws {
        let (saved, now) = try Self.savedOnTheWay()
        let (coordinator, world) = try Self.load([Self.actor: saved], at: 300, gameSeconds: now)
        world.pathConnects = false
        coordinator.advance()
        #expect(world.offscreenPathGoals.map(\.point.x) == [2000])
        #expect(world.scriptEvents.isEmpty)
    }

    /// Its cell is not loaded yet, or not any more. Its first update covers half a game hour.
    @Test func anActorThatWasLoadedGoesOnUnloaded() throws {
        let (away, now) = try Self.savedOnTheWay()
        var saved = away
        saved.unloaded = nil
        let (coordinator, world) = try Self.load([Self.actor: saved], at: 300, gameSeconds: now)
        world.offscreenPlaces = [0x700: Self.hall(20000)]
        coordinator.advance()
        // 1800 game seconds are 90 real ones, at 100 units a second.
        #expect(world.offscreenMoves.map(\.place.point.x) == [9300])
        #expect(world.scriptEvents.isEmpty)
        Schedule.update(coordinator, world)
        #expect(world.offscreenMoves.last?.place.point.x == 9600)
    }

    @Test func anotherPackageStartsAsUsual() throws {
        let other = SavedPackageRun(package: FormID(0x101), steps: [SavedPackageStep(node: 0)])
        let (coordinator, world) = try Self.load([Self.actor: other], at: 0, gameSeconds: 0)
        coordinator.advance()
        #expect(world.scriptEvents == [.begin])
        #expect(coordinator.waitingRuns.isEmpty)
    }
}
