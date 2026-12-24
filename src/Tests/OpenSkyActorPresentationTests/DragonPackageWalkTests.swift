// A dragon whose package walks it comes down first
// (docs/skyrim/world/dragon-package-flight.md#travel).

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct DragonPackageWalkTests {
    private static let dragon = ReferenceKey.generated(7)
    private static let tower = DragonPerch(
        reference: .generated(9), feet: SIMD3(0, 0, 900), yaw: 1
    )

    private func setUp(
        _ flight: DragonPackageFlight
    ) -> (DragonFlightCoordinator, FakeDragonFlightWorld) {
        let world = FakeDragonFlightWorld()
        var candidate = DragonFlightCandidate(key: Self.dragon, feet: .zero, yaw: 0)
        candidate.packageFlight = flight
        world.candidates = [candidate]
        world.perches = [Self.tower]
        return (DragonFlightCoordinator(world: world), world)
    }

    @Test func aDragonOnTheGroundStaysDown() {
        let (flight, world) = setUp(.ground)
        flight.tick(deltaTime: 0.1)
        #expect(flight.phase(of: Self.dragon) == .grounded)
        #expect(world.held.isEmpty)
    }

    @Test func aCruisingDragonLandsAndIsReleased() {
        let marker = SkyMarker(point: SIMD3(0, 0, 3000), yaw: 0)
        let (flight, world) = setUp(.skyMarker(marker, radius: 500))
        flight.tick(deltaTime: 0.1)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        world.candidates[0].packageFlight = .ground
        for _ in 0 ..< 60 * 30 where world.released.isEmpty {
            flight.tick(deltaTime: 1.0 / 30)
        }
        #expect(world.released == [Self.dragon])
        #expect(world.lastMove?.feet.z == 0)
    }

    @Test func aPerchedDragonLeavesItsPerchWithoutATakeOff() {
        let (flight, world) = setUp(.perch(Self.tower.reference))
        flight.tick(deltaTime: 0.1)
        #expect(flight.phase(of: Self.dragon) == .perched)
        world.raised = []
        world.candidates[0].packageFlight = .ground
        flight.tick(deltaTime: 0.1)
        #expect(flight.phase(of: Self.dragon) == .grounded)
        #expect(world.leftPerches == [Self.dragon])
        #expect(world.released == [Self.dragon])
        #expect(world.raised.isEmpty)
    }
}
