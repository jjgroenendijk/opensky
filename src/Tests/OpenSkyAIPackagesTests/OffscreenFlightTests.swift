// The straight legs of a flyer that no loaded cell holds: orbits, hovers, Sky Markers, and
// perches (docs/skyrim/world/dragon-package-flight.md#without-3d). Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct OffscreenFlightTests {
    private typealias Bench = OffscreenBench

    /// A centre 3,000 units away and 4,000 up is 5,000 units off: 2.5 s at 2,000.
    private static func orbit() -> OffscreenBench {
        var bench = Bench(
            .orbit, [Bench.near(0x701), .float(1000), .float(2000), .float(4000)],
            place: Bench.outside(3000, near: .marker)
        )
        bench.world.flies = true
        bench.start()
        return bench
    }

    @Test func anOrbitFliesStraightToItsCentreAndHeightAndSucceeds() {
        var bench = Self.orbit()
        #expect(bench.update() == nil)
        #expect(bench.kind == .flies)
        #expect(simd_distance(bench.here.point, SIMD3(1200, 0, 1600)) < 0.1)
        #expect(bench.update(after: 2) == .success)
        #expect(bench.here.point == SIMD3(3000, 0, 4000))
        #expect(bench.world.offscreenPathGoals.isEmpty, "a flight asks for no path")
        #expect(bench.update() == .success)
        #expect(bench.kind == .stays, "it flies no circle")
    }

    @Test func anOrbitInATimeSkipEndsAtItsCentre() {
        var bench = Self.orbit()
        #expect(bench.update(skip: .travel(seconds: 4, timescale: 20)) == .success)
        #expect(bench.here.point == SIMD3(3000, 0, 4000))
    }

    @Test func aFlyerInAnotherSpaceAndAnActorThatDoesNotFlyStay() {
        var indoors = Self.orbit()
        indoors.start(at: Bench.room)
        #expect(indoors.update(after: 60) == nil)
        #expect(indoors.here == Bench.room)
        var walker = Self.orbit()
        walker.world.flies = false
        #expect(walker.update(after: 60) == nil)
        #expect(walker.here.point == .zero)
        #expect(walker.kind == .stays)
    }

    @Test func aHoverFliesToItsPoint() {
        var bench = Bench(
            .hover, [Bench.near(0x701), .float(500)], place: Bench.outside(1000, near: .marker)
        )
        bench.world.flies = true
        bench.start()
        #expect(bench.update() == .success)
        #expect(bench.here.point == SIMD3(1000, 0, 500))
    }

    // MARK: - Sky Markers

    /// The second marker has a wait of 3 s.
    private static func patrol(overSkyMarkers: Bool = true) -> OffscreenBench {
        var bench = Bench(.patrol, [Bench.target(0x701), .float(0), .boolean(false)])
        bench.world.flies = true
        bench.world.skyMarkerReferences = overSkyMarkers ? [Bench.thing] : []
        bench.world.offscreenStops = [
            OffscreenPatrolStop(place: Bench.outside(0, near: .marker)),
            OffscreenPatrolStop(place: Bench.outside(4895, near: .marker), seconds: 3),
            OffscreenPatrolStop(place: Bench.outside(8895, near: .marker))
        ]
        bench.start()
        return bench
    }

    /// 4,895 units at 2,000 take 2.4475 s. The time left over goes into the wait, and what
    /// the wait leaves goes into the next leg.
    @Test func aPatrolFliesFromSkyMarkerToSkyMarker() {
        var bench = Self.patrol()
        #expect(bench.update() == nil)
        #expect(bench.kind == .flies)
        #expect(abs(bench.here.point.x - 2000) < 0.1)
        #expect(bench.update(after: 1.4) == nil)
        #expect(abs(bench.here.point.x - 4800) < 0.1, "95 units before it is not there")
        #expect(bench.machine.timer == nil)
        #expect(bench.update(after: 1.0475) == nil)
        #expect(bench.here.point.x == 4895)
        #expect(bench.machine.timer.map { abs($0 - 2) < 0.01 } == true)
        #expect(bench.update(after: 3) == nil)
        #expect(abs(bench.here.point.x - 6895) < 25)
        #expect(bench.update(after: 2) == .success)
        #expect(bench.here.point.x == 8895, "it stays at the last marker")
    }

    @Test func aFlyerWalksToAnOrdinaryMarker() {
        var bench = Self.patrol(overSkyMarkers: false)
        #expect(bench.update() == nil)
        #expect(bench.update() == nil)
        #expect(bench.kind == .walks)
        #expect(abs(bench.here.point.x - 100) < 1)
    }

    /// 2.4 s of way and 1.6 s of the wait.
    @Test func aTimeSkipCountsTheFlightToASkyMarker() {
        var bench = Self.patrol()
        bench.world.hasOffscreenRoute = false
        #expect(bench.update(skip: .travel(seconds: 4, timescale: 20)) == nil)
        #expect(bench.here.point.x == 4895)
        #expect(bench.machine.timer.map { abs($0 - 1.4475) < 0.01 } == true)
    }

    // MARK: - Perches

    @Test func aFlyerFliesToItsPerchAndWalksToItsBed() {
        var perch = Bench.outside(3000, near: .furniture)
        perch.heading = 1
        var bench = Bench(.sit, [Bench.target(0x701)], place: perch)
        bench.world.flies = true
        bench.start()
        #expect(bench.update() == nil)
        #expect(bench.kind == .flies)
        #expect(bench.update() == nil)
        #expect(bench.here.point.x == 3000)
        #expect(bench.here.heading == 1)
        var bed = Bench(.sleep, [Bench.target(0x701)], place: perch)
        bed.world.flies = true
        bed.start()
        #expect(bed.update() == nil)
        #expect(bed.kind == .walks)
    }

    // MARK: - The schedule

    /// A package with an Orbit 9,000 units away and then a Travel to an ordinary place.
    private static func schedule() throws -> (PackageCoordinator, FakePackageWorld) {
        let place = { (id: UInt32) in
            Package.DataValue.location(Package.Location(rawKind: 0, value: id, radius: 0))
        }
        let inputs: [Package.DataValue] = [
            place(0x701), .float(1000), .float(2000), .float(0), place(0x702)
        ]
        var package = try PackageRuntimeFixture.package(
            id: 0x101, editorID: "OrbitThenGo", procedureNames: ["Orbit", "Travel"],
            dataInputs: inputs.enumerated().map {
                Package.DataInput(index: Int8($0.offset), type: "Input", value: $0.element)
            }
        )
        package.details.branches = [
            PackageDetails.Branch(type: "Sequence", branchCount: 2),
            PackageDetails.Branch(
                type: "Procedure", procedureType: "Orbit", dataInputIndexes: [0, 1, 2, 3]
            ),
            PackageDetails.Branch(
                type: "Procedure", procedureType: "Travel", dataInputIndexes: [4]
            )
        ]
        let actor = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x101])
        let world = FakePackageWorld()
        world.flies = true
        world.offscreenPlaces = [
            0x701: Bench.outside(9000, near: .marker), 0x702: Bench.outside(20000)
        ]
        world.offscreenActorList = [OffscreenActor(
            key: Bench.actor, base: FormID(0x600), place: Bench.outside(0)
        )]
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [0x600: actor], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        return (coordinator, world)
    }

    /// Each update comes 3 real seconds after the last one, so a leg is 6,000 units.
    @Test func theNextStepRunsOnceTheOrbitIsAtItsCentre() throws {
        let (coordinator, world) = try Self.schedule()
        let kind = { coordinator.offscreen.steps[Bench.actor]?.kind }
        coordinator.advance()
        #expect(world.offscreenMoves.isEmpty)
        OffscreenScheduleTests.update(coordinator, world)
        #expect(world.offscreenMoves.map(\.place.point.x) == [6000])
        #expect(kind() == .flies)
        #expect(coordinator.offscreenReadout(for: Bench.actor)?.hasPrefix("flies") == true)
        #expect(world.offscreenPathGoals.isEmpty)
        OffscreenScheduleTests.update(coordinator, world)
        #expect(world.offscreenMoves.last?.place.point.x == 9000)
        #expect(world.offscreenPathGoals.isEmpty)
        OffscreenScheduleTests.update(coordinator, world)
        #expect(world.offscreenPathGoals.map(\.point.x) == [20000], "the Travel has begun")
        OffscreenScheduleTests.update(coordinator, world)
        #expect(kind() == .walks)
        #expect(world.offscreenMoves.last.map { abs($0.place.point.x - 9300) < 1 } == true)
    }

    @Test func aFlyerThatRanAtTheHighLevelFliesAtItsRunSpeed() throws {
        let (coordinator, world) = try Self.schedule()
        coordinator.advance()
        coordinator.offscreen.runs[Bench.actor]?.runs = true
        OffscreenScheduleTests.update(coordinator, world)
        #expect(world.offscreenMoves.last?.place.point.x == 9000)
    }
}
