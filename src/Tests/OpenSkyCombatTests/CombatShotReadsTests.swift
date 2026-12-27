// What a shot reads from the fight and its world: how fast a target moves, whom a flame
// passes, and the end of the package that fired it.

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct CombatShotReadsTests {
    private static let ghost = ReferenceKey.generated(30)
    private static let horse = ReferenceKey.generated(31)
    private static let runner = ReferenceKey.generated(32)

    private static func coordinator(_ world: FakeCoordinatorWorld) -> CombatCoordinator {
        CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    /// The lead of a spell uses the speed of the newest step; an old track counts as still.
    @Test func aTargetsVelocityIsForgottenWhenNobodyTracksIt() {
        let (runtime, world) = CombatLoopFixture.session()
        defer { withExtendedLifetime(world) {} }
        let strikes = CombatLoopRuntime.BehaviorStrikes(owner: runtime)
        let step = CombatLoopRuntime.fixedStepSeconds
        #expect(runtime.combatVelocity(of: Self.runner) == .zero)
        strikes.track(MeleeTarget(key: Self.runner, feet: .zero))
        CombatLoopFixture.run(runtime, seconds: step)
        strikes.track(MeleeTarget(key: Self.runner, feet: SIMD3(100 * step, 0, 0)))
        #expect(simd_distance(runtime.combatVelocity(of: Self.runner), SIMD3(100, 0, 0)) < 0.01)
        CombatLoopFixture.run(runtime, seconds: step * 3)
        #expect(runtime.combatVelocity(of: Self.runner) == .zero)
    }

    /// The mount passes only the flame of its rider.
    @Test func aFlamePassesGhostsAndTheRidersOwnMount() {
        let world = FakeCoordinatorWorld()
        world.calls.ghosts = [Self.ghost]
        world.playerMount = Self.horse
        let part = Self.coordinator(world).projectileWorld
        #expect(part.flamePasses(Self.ghost, from: Self.runner))
        #expect(part.flamePasses(Self.horse, from: .player))
        #expect(!part.flamePasses(Self.horse, from: Self.runner))
        #expect(!part.flamePasses(Self.runner, from: .player))
    }

    /// The end of a package reaches the arrows of its actor that still fly.
    @Test func theEndOfAPackageMakesItsArrowsNormalAttacks() throws {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        let projectiles = try #require(coordinator.archery).projectiles
        let shot = ProjectileRuntimeTests.shot(
            profile: ProjectileRuntimeTests.flatProfile(), ammunition: nil
        )
        var arrow = try #require(shot.payload.arrow)
        arrow.options = .startsNoFight
        let fired = try #require(projectiles.fire(
            ProjectileShot(profile: shot.profile, payload: .arrow(arrow))
        ))
        coordinator.loopWorld.endPackageShots(by: Self.runner)
        #expect(projectiles.live.map(\.payload.provokes) == [false])
        coordinator.loopWorld.endPackageShots(by: fired.shooter)
        #expect(projectiles.live.map(\.payload.provokes) == [true])
    }
}
