// Debris from a destruction stage: the copies each piece makes, physics pieces that fall and
// fade, and particle pieces that stay.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import simd
import Testing

@MainActor
struct ExplosionDebrisTests {
    private static let spawn = DebrisSpawn(total: 6, center: .zero, scale: 1, floor: nil)

    /// A physics piece falls to the ground below it, fades over its last second, and goes at
    /// 90 s; a particle piece stays put, is ten times bigger, and goes at 10 s.
    @Test func debrisPiecesFollowTheirCollisionFlag() throws {
        let world = FakeOriginExplosionWorld()
        world.wallDistance = 50
        let runtime = try ExplosionRuntime(
            records: ExplosionRuntimeTests.records(),
            itemPlugin: ExplosionRuntimeTests.plugin,
            world: world
        )
        #expect(runtime.throwDebris(
            ExplosionRuntimeTests.key(0x911),
            at: SIMD3(0, 0, 100),
            scale: 2,
            count: 6
        ) == 5)
        let physics = runtime.debris.filter(\.isPhysics)
        let particles = runtime.debris.filter { !$0.isPhysics }
        #expect(physics.count == 4 && physics.allSatisfy { $0.scale == 2 && $0.floor == 50 })
        #expect(particles.count == 1 && particles.allSatisfy { $0.scale == 20 })
        #expect(runtime.debris.allSatisfy { $0.velocity == .zero })
        runtime.advance(1)
        #expect(runtime.debris.filter(\.isPhysics).allSatisfy { $0.position.z == 50 })
        #expect(runtime.debris.filter { !$0.isPhysics }.allSatisfy { $0.position.z == 100 })
        runtime.advance(9.5)
        #expect(runtime.debris.count == 4)
        runtime.advance(79)
        #expect(runtime.debris.allSatisfy { abs($0.opacity - 0.5) < 1e-3 })
        runtime.advance(1)
        #expect(runtime.debris.isEmpty)
        withExtendedLifetime(world) {}
    }

    /// The copies per piece: percentage × total ÷ 100 rounded down, or one copy while the
    /// running sum is below the total.
    @Test(arguments: [
        ([10, 10, 10], 6, [1, 1, 1]),
        ([10, 10, 10], 2, [1, 1]),
        ([100, 10], 6, [6]),
        ([0, 50], 4, [2])
    ])
    func debrisCopiesFollowTheCountRule(percentages: [UInt8], total: Int, copies: [Int]) {
        let models = percentages.enumerated().map {
            Debris.Model(percentage: $1, path: "piece\($0).nif", hasCollision: false)
        }
        #expect(DebrisSelection.counts(models, total: total).map(\.copies) == copies)
    }

    @Test func debrisFacingIsSeeded() throws {
        let models = try ExplosionRuntimeTests.records().debris.records.first?.record.models ?? []
        let first = DebrisSelection.spawn(models, Self.spawn, seed: 7)
        #expect(first == DebrisSelection.spawn(models, Self.spawn, seed: 7))
        #expect(Set(first.map(\.rotation.vector)).count == first.count)
    }
}
