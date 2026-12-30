// The Orbit and Hover packages of a dragon: a new radius for each lap, and the start in the air
// (docs/skyrim/world/dragon-package-flight.md#orbit).

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
@testable import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct DragonOrbitPackageTests {
    private static let dragon = ReferenceKey.generated(7)
    private static let orbit = PackageOrbit(
        center: SIMD3(1000, 0, 5000), radii: 6000, 3000
    )

    private func setUp(
        _ flight: PackageFlightTarget
    ) -> (DragonFlightCoordinator, FakeDragonFlightWorld) {
        let world = FakeDragonFlightWorld()
        var candidate = DragonFlightCandidate(key: Self.dragon, feet: .zero, yaw: 2)
        candidate.packageFlight = flight
        candidate.flightRadius = 500
        world.candidates = [candidate]
        return (DragonFlightCoordinator(world: world), world)
    }

    private func flyUntilReached(
        _ flight: DragonFlightCoordinator, _ world: FakeDragonFlightWorld
    ) {
        world.reachedPackageTargets = []
        for _ in 0 ..< 120 * 30 where world.reachedPackageTargets.isEmpty {
            flight.tick(deltaTime: 1.0 / 30)
        }
    }

    @Test func anOrbitStartsCruisingAboveItsCenter() {
        let (flight, world) = setUp(.orbit(Self.orbit))
        world.graphIsStarting = true
        flight.tick(deltaTime: 1.0 / 30)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect(world.lastMove?.feet == Self.orbit.center)
        #expect(world.lastMove?.yaw == 2)
        #expect(world.raised.isEmpty)
        world.graphIsStarting = false
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.raised == [DragonFlightGraphNames.cruiseStart])
    }

    /// Each lap ends the step, and the next one has another radius out of the range.
    @Test func eachLapHasItsOwnRadius() throws {
        let (flight, world) = setUp(.orbit(Self.orbit))
        var radii: [Float] = []
        for _ in 0 ..< 3 {
            flight.tick(deltaTime: 1.0 / 30)
            try radii.append(#require(flight.packageCircles[Self.dragon]?.radius))
            flyUntilReached(flight, world)
            #expect(world.reachedPackageTargets == [Self.dragon])
        }
        #expect(Set(radii).count == 3)
        #expect(radii.allSatisfy { (3000 ... 6000).contains($0) })
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect(abs((world.lastMove?.feet.z ?? 0) - 5000) < 1000)
    }

    @Test func aHoverStartsHoveringAtItsPoint() {
        let point = SIMD3<Float>(500, 200, 4000)
        let (flight, world) = setUp(.hover(point, radius: 0))
        flight.tick(deltaTime: 1.0 / 30)
        #expect(flight.phase(of: Self.dragon) == .hovering)
        for _ in 0 ..< 60 {
            flight.tick(deltaTime: 1.0 / 30)
        }
        #expect(flight.phase(of: Self.dragon) == .hovering)
        #expect(world.lastMove?.feet == point)
        #expect(world.reachedPackageTargets.first == Self.dragon)
    }

    /// docs/skyrim/world/dragon-flight.md: a forced order and a fight come before the package
    /// path, which alone is flown at walk speed.
    @Test func anOrderAndAFightComeBeforeThePackagePath() {
        let (flight, world) = setUp(.orbit(Self.orbit))
        #expect(flight.fliesPackagePath(world.candidates[0]))
        var idle = world.candidates[0]
        idle.packageFlight = nil
        #expect(!flight.fliesPackagePath(idle))
        flight.order(.takeOff, for: Self.dragon)
        #expect(!flight.fliesPackagePath(world.candidates[0]))
    }

    /// A dragon that is elsewhere flies to the hover point first.
    @Test func aCruisingDragonFliesToItsHoverPoint() {
        let (flight, world) = setUp(.orbit(Self.orbit))
        flight.tick(deltaTime: 1.0 / 30)
        let point = SIMD3<Float>(9000, 0, 5000)
        world.candidates[0].packageFlight = .hover(point, radius: 1000)
        flight.tick(deltaTime: 1.0 / 30)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        flyUntilReached(flight, world)
        #expect(flight.phase(of: Self.dragon) == .hovering)
        world.candidates[0].packageFlight = .orbit(Self.orbit)
        flight.tick(deltaTime: 1.0 / 30)
        #expect(flight.phase(of: Self.dragon) == .cruising)
    }
}
