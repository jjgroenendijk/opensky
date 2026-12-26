// A dragon that a script disables and enables again starts at the place of its package
// (docs/skyrim/world/dragon-package-flight.md#the-place-set-up).

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct DragonRestartTests {
    private static let dragon = ReferenceKey.generated(7)
    private static let tower = DragonPerch(
        reference: .generated(40), feet: SIMD3(2000, 0, 900), yaw: .pi
    )

    /// A script that disables a flying dragon and enables it again at once puts it at the place
    /// of its package, here its perch.
    @Test func aDragonEnabledAgainStartsAtThePlaceOfItsPackage() {
        let world = FakeDragonFlightWorld()
        var candidate = DragonFlightCandidate(key: Self.dragon, feet: .zero, yaw: 0)
        candidate.packageFlight = .point(SIMD3(90000, 0, 0))
        world.candidates = [candidate]
        world.perches = [Self.tower]
        let flight = DragonFlightCoordinator(world: world)
        for _ in 0 ..< 240 {
            flight.tick(deltaTime: 1.0 / 30)
        }
        #expect(flight.phase(of: Self.dragon) == .cruising)
        world.candidates[0].packageFlight = .perch(Self.tower.reference)
        flight.startAnew(Self.dragon)
        #expect(world.released == [Self.dragon])
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.instantEntries == [Self.tower.reference])
        #expect(flight.phase(of: Self.dragon) == .perched)
        #expect(world.lastMove?.feet == Self.tower.feet)

        flight.startAnew(Self.dragon)
        #expect(world.leftPerches == [Self.dragon])
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.instantEntries.count == 2, "each enable gives a new entry")
    }
}
