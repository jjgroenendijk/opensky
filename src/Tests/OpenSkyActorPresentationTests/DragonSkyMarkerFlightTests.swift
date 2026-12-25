// A patrol along Sky Markers: the dragon starts in the air, already cruising, and flies from
// marker to marker (docs/skyrim/world/dragon-package-flight.md).

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct DragonSkyMarkerFlightTests {
    private static let dragon = ReferenceKey.generated(7)
    private static let first = SkyMarker(point: SIMD3(1000, 2000, 12671), yaw: 1.5)
    private static let second = SkyMarker(point: SIMD3(1000, 6700, 11210), yaw: 2)
    private static let radius: Float = 2048

    private func setUp(
        at marker: SkyMarker = first
    ) -> (DragonFlightCoordinator, FakeDragonFlightWorld) {
        let world = FakeDragonFlightWorld()
        var candidate = DragonFlightCandidate(key: Self.dragon, feet: .zero, yaw: 0)
        candidate.packageFlight = .skyMarker(marker, radius: Self.radius)
        candidate.flightRadius = 400
        world.candidates = [candidate]
        world.takeOffTrees["ActionFlyStart"] = [
            DragonLandingClip(event: "FlyStartCruise"), DragonLandingClip(event: "TakeOff")
        ]
        return (DragonFlightCoordinator(world: world), world)
    }

    private func step(_ flight: DragonFlightCoordinator) {
        flight.tick(deltaTime: 1.0 / 30)
    }

    @Test func aPatrolAtASkyMarkerStartsCruisingWithoutATakeOff() {
        let (flight, world) = setUp()
        step(flight)
        #expect(world.raised == ["FlyStartCruise"])
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect((world.lastMove?.feet.z ?? 0) > 12000)
        for _ in 0 ..< 60 {
            step(flight)
        }
        #expect(world.raised == ["FlyStartCruise"], "no take-off, and one cruise start")
    }

    /// The start waits for the graph: until then the dragon stands still in the air.
    @Test func theCruiseStartWaitsForTheGraph() {
        let (flight, world) = setUp()
        world.takeOffTrees = [:]
        world.graphIsStarting = true
        for _ in 0 ..< 30 {
            step(flight)
        }
        #expect(world.raised.isEmpty)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect(world.lastMove?.feet == Self.first.point)
        #expect(world.lastMove?.yaw == Self.first.yaw)
        world.graphIsStarting = false
        step(flight)
        #expect(world.raised == [DragonFlightGraphNames.cruiseStart])
    }

    /// A dragon that flew when the game was saved goes on from its saved place.
    @Test func aLoadedDragonFliesOnFromItsSavedPlace() {
        let (before, old) = setUp()
        step(before)
        step(before)
        #expect(before.savedFlights() == [Self.dragon: true])
        #expect(old.lastMove != nil, "the coordinator does not keep its world")
        let (flight, world) = setUp(at: Self.second)
        let place = SIMD3<Float>(1000, 4000, 12000)
        world.candidates[0] = Self.moved(world.candidates[0], to: place)
        flight.resumeFlights(before.savedFlights())
        #expect(flight.savedFlights() == [Self.dragon: true])
        world.graphIsStarting = true
        step(flight)
        #expect(world.lastMove?.feet == place)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        world.graphIsStarting = false
        for _ in 0 ..< 60 * 30 where world.reachedPackageTargets.isEmpty {
            step(flight)
        }
        #expect(world.reachedPackageTargets == [Self.dragon])
        #expect(world.raised == ["FlyStartCruise"])
    }

    private static func moved(
        _ candidate: DragonFlightCandidate, to feet: SIMD3<Float>
    ) -> DragonFlightCandidate {
        var moved = DragonFlightCandidate(key: candidate.key, feet: feet, yaw: candidate.yaw)
        moved.packageFlight = candidate.packageFlight
        moved.flightRadius = candidate.flightRadius
        return moved
    }

    /// The place set-up belongs to a cruise start, and a load makes none.
    @Test func aDragonSavedOnTheGroundIsNotPutInTheAir() {
        let (flight, world) = setUp()
        flight.resumeFlights([Self.dragon: false])
        world.graphIsStarting = true
        step(flight)
        #expect(flight.phase(of: Self.dragon) == .grounded)
        #expect(world.raised.isEmpty)
        #expect(flight.savedFlights() == [Self.dragon: false])
    }

    /// The dragon of the replaced world leaves first, and the one of the save takes the flight.
    @Test func aLoadWaitsForTheDragonOfTheSave() {
        let (flight, world) = setUp()
        step(flight)
        flight.resumeFlights([Self.dragon: true])
        #expect(flight.flights.isEmpty)
        step(flight)
        #expect(flight.flights.isEmpty)
        let dragons = world.candidates
        world.candidates = []
        step(flight)
        #expect(flight.savedFlights() == [Self.dragon: true])
        world.candidates = dragons
        step(flight)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect(flight.waitingFlights.isEmpty)
    }

    /// The clip of a take-off is not in a save.
    @Test func aDragonThatTakesOffIsNotSaved() {
        let (flight, world) = setUp()
        world.candidates[0].packageFlight = .point(SIMD3(3000, 0, 0))
        step(flight)
        #expect(flight.phase(of: Self.dragon) == .takingOff)
        #expect(flight.savedFlights().isEmpty)
    }

    /// A take-off order needs no graph to be given, but the action would be lost.
    @Test func aTakeOffWaitsForTheGraph() {
        let (flight, world) = setUp()
        world.candidates[0].packageFlight = .point(SIMD3(3000, 0, 0))
        world.graphIsStarting = true
        step(flight)
        #expect(flight.phase(of: Self.dragon) == .grounded)
        #expect(world.raised.isEmpty)
        world.graphIsStarting = false
        world.takeOffTrees = [:]
        step(flight)
        #expect(flight.phase(of: Self.dragon) == .takingOff)
    }

    /// The first marker is reached at once, the second when the dragon is near its height, and
    /// a finished patrol keeps the dragon at its last marker.
    @Test func thePatrolFliesToEachMarker() {
        let (flight, world) = setUp()
        step(flight)
        #expect(world.reachedPackageTargets.isEmpty)
        step(flight)
        #expect(world.reachedPackageTargets == [Self.dragon])

        world.candidates[0].packageFlight = .skyMarker(Self.second, radius: Self.radius)
        world.reachedPackageTargets = []
        for _ in 0 ..< 60 * 30 where world.reachedPackageTargets.isEmpty {
            step(flight)
        }
        #expect(world.reachedPackageTargets == [Self.dragon])
        let feet = world.lastMove?.feet ?? .zero
        #expect(abs(feet.z - Self.second.point.z) < 250)

        var farthest: Float = 0
        for _ in 0 ..< 60 * 30 {
            step(flight)
            farthest = max(
                farthest,
                simd_distance(world.lastMove?.feet ?? .zero, Self.second.point)
            )
        }
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect(farthest < 12000)
    }

    /// A radius of 0 counts as 35, and a marker under a stored height is raised above it.
    @Test func aMarkerUnderARoofIsRaised() {
        let (flight, world) = setUp(at: SkyMarker(point: SIMD3(0, 0, 1000), yaw: 0))
        world.candidates[0].packageFlight = .skyMarker(
            SkyMarker(point: SIMD3(9000, 0, 1000), yaw: 0), radius: 0
        )
        world.maxHeight = 3000
        for _ in 0 ..< 60 * 30 where world.reachedPackageTargets.isEmpty {
            step(flight)
        }
        #expect(!world.reachedPackageTargets.isEmpty)
        #expect((world.lastMove?.feet.z ?? 0) > 2500)
    }
}
