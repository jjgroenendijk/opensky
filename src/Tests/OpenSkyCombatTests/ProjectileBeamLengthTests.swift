import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import Testing

/// A beam is one ray along its range, cut short where it meets geometry.
@MainActor
struct ProjectileBeamLengthTests {
    static func beamShot() -> ProjectileShot {
        var profile = ProjectileRuntimeTests.flatProfile(range: 3000)
        profile.kind = .beam
        return ProjectileRuntimeTests.shot(profile: profile)
    }

    @Test func aBeamThatMeetsNothingReachesItsWholeRange() {
        let world = FakeProjectileWorld()
        let runtime = ProjectileRuntimeTests.runtime(world: world)

        let beam = runtime.fire(Self.beamShot())

        #expect(beam?.beamLength == 3000)
    }

    @Test func aBeamStopsAtTheWallItMeets() {
        let world = FakeProjectileWorld()
        world.wall = FakeProjectileWorld.Wall(x: 800, reference: FormID(0x0002_0000))
        let runtime = ProjectileRuntimeTests.runtime(world: world)

        let beam = runtime.fire(Self.beamShot())

        #expect(abs((beam?.beamLength ?? 0) - 800) < 5)
    }

    @Test func aShotThatIsNoBeamHasNoBeamLength() {
        let runtime = ProjectileRuntimeTests.runtime(world: FakeProjectileWorld())

        let arrow = runtime
            .fire(ProjectileRuntimeTests.shot(profile: ProjectileRuntimeTests.flatProfile()))

        #expect(arrow?.beamLength == nil)
    }
}
