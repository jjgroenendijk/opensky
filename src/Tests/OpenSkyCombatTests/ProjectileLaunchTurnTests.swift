// The launch direction of a player's shot: the tilt first, then the turn toward the aim point
// (the example table of docs/skyrim/combat/assist.md#turning-the-projectile).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import simd
import Testing

@MainActor
struct ProjectileLaunchTurnTests {
    private static let foe = ReferenceKey.generated(91)

    private static func arrow(isBolt: Bool = false) -> ProjectileShot {
        var shot = ProjectileShot(
            profile: ProjectileProfile(speed: 1000, gravityFactor: 0, range: 4000),
            payload: .arrow(ArrowPayload(
                damage: ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 5),
                ammunition: FormID(0x0001_397D)
            ))
        )
        shot.isBolt = isBolt
        return shot
    }

    /// The launch angles in degrees, to the right and up.
    private func launch(
        _ shot: ProjectileShot, firstPerson: Bool = true, point: SIMD2<Float>?
    ) throws -> SIMD2<Float> {
        let world = FakeProjectileWorld()
        world.shooter = ProjectileShooter(
            key: .player, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: firstPerson,
            location: nil
        )
        world.aimPoint = point.map { angles in
            let yaw = -angles.x * .pi / 180
            let pitch = angles.y * .pi / 180
            return SIMD3(cos(yaw) * cos(pitch), sin(yaw) * cos(pitch), sin(pitch)) * 500
        }
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        let direction = try #require(runtime.fire(shot)).launchDirection
        return SIMD2(
            -atan2(direction.y, direction.x), asin(direction.z)
        ) * 180 / .pi
    }

    private func expect(
        _ actual: SIMD2<Float>, _ right: Float, _ up: Float,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(
            simd_distance(actual, SIMD2(right, up)) < 0.01, "\(actual)",
            sourceLocation: sourceLocation
        )
    }

    @Test func aShotWithoutAnAimPointKeepsItsTilt() throws {
        try expect(launch(Self.arrow(), point: nil), 0, 2)
        try expect(launch(Self.arrow(isBolt: true), point: nil), 0, 1)
    }

    @Test func theTurnIsCountedFromTheTiltedLine() throws {
        try expect(launch(Self.arrow(), point: SIMD2(3, 0)), 1, 1)
        try expect(launch(Self.arrow(), point: SIMD2(0.6, 1.5)), 0.6, 1.5)
        try expect(launch(Self.arrow(), firstPerson: false, point: .zero), 0, 0.5)
        try expect(launch(Self.arrow(), firstPerson: false, point: SIMD2(3, 0)), 2, 0.5)
    }

    @Test func aLobbedShotDoesNotTurn() throws {
        var profile = ProjectileProfile(speed: 1000, gravityFactor: 0, range: 4000)
        profile.kind = .lobber
        let shot = ProjectileShot(profile: profile, payload: .bare)
        try expect(launch(shot, point: SIMD2(3, 0)), 0, 0)
    }

    /// Without an aim point it leaves on the aim line. With one, the limit counts from the
    /// line of an arrow.
    @Test func aShotWithoutAmmunitionHasNoTiltOfItsOwn() throws {
        let profile = ProjectileProfile(speed: 1000, gravityFactor: 0, range: 4000)
        let shot = ProjectileShot(profile: profile, payload: .bare)
        try expect(launch(shot, point: nil), 0, 0)
        try expect(launch(shot, point: .zero), 0, 1)
    }

    @Test func anArrowLeavesTheHandAndASpellItsOwnShooter() throws {
        let world = FakeProjectileWorld()
        world.launchPoint = SIMD3(10, 20, 90)
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        #expect(try #require(runtime.fire(Self.arrow())).launchPosition == SIMD3(10, 20, 90))
        let bare = ProjectileShot(
            profile: ProjectileProfile(speed: 1000, gravityFactor: 0, range: 4000), payload: .bare
        )
        #expect(try #require(runtime.fire(bare)).launchPosition == world.shooter.origin)
    }
}
