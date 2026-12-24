// The explosion a projectile carries: the record its spell chose, its size, and its rotation.
// Rules: docs/skyrim/combat/explosions.md#a-spells-explosion.

import OpenSkyCombat
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import simd
import Testing

@MainActor
struct ProjectileExplosionSpecTests {
    private static func profile() -> ProjectileProfile {
        var profile = ProjectileProfile(speed: 1000, gravityFactor: 0, range: 4000)
        profile.explosion = FormID(0x900)
        return profile
    }

    @Test func theRecordOfTheSpellWinsOverTheProjectiles() throws {
        let runtime = try ExplosionRuntimeTests.runtime(world: FakeExplosionWorld())
        var profile = Self.profile()
        #expect(runtime.spec(of: profile)?.name == "TestBlast2304")
        profile.explosionRecord = ExplosionRuntimeTests.key(0x920)
        #expect(runtime.spec(of: profile)?.name == "TestFeetBlast")
        profile.explosionRecord = nil
        profile.explosion = nil
        #expect(runtime.spec(of: profile) == nil)
    }

    @Test func theSpellsAreaReplacesTheRadiusAndTheScaleGrowsIt() throws {
        let runtime = try ExplosionRuntimeTests.runtime(world: FakeExplosionWorld())
        var profile = Self.profile()
        #expect(runtime.spec(of: profile)?.radius == 200)
        profile.explosionScale = 1.5
        #expect(runtime.spec(of: profile)?.radius == 300)
        profile.explosionRadius = 220
        profile.isExplosionHostile = false
        let spec = try #require(runtime.spec(of: profile))
        #expect(spec.radius == 330)
        #expect(!spec.isHostile)
    }

    @Test func aPlacedHazardLearnsWhomToBlame() throws {
        let world = FakeExplosionWorld()
        let runtime = try ExplosionRuntimeTests.runtime(world: world)
        let spec = try #require(runtime.spec(for: ExplosionRuntimeTests.key(0x900)))
        let origin = ExplosionOrigin(shooter: ExplosionRuntimeTests.npc)
        runtime.detonate(spec, at: .zero, cause: .spell, origin: origin)
        runtime.detonate(spec, at: .zero, cause: .script)
        #expect(world.hazardCauses == [ExplosionRuntimeTests.npc, nil])
    }

    /// Its model faces along the flight, and a shot that lies still the way it was fired.
    @Test func aProjectileTurnsItsExplosionWithItsModel() {
        var shot = LiveProjectile(
            id: 1, shooter: .player, profile: Self.profile(),
            payload: .arrow(ArrowPayload(
                damage: ArcheryDamage.resolve(bowDamage: 0, arrowDamage: 0, skill: 0)
            )),
            launchPosition: .zero, launchDirection: SIMD3(1, 0, 0), location: nil,
            state: ProjectileFlight.launch(
                from: .zero, along: SIMD3(1, 0, 0), profile: Self.profile()
            )
        )
        #expect(abs(shot.modelRotation.z - .pi / 2) < 1e-5)
        shot.state.velocity = SIMD3(0, 500, 0)
        #expect(simd_length(shot.modelRotation) < 1e-5)
        shot.state.velocity = .zero
        #expect(abs(shot.modelRotation.z - .pi / 2) < 1e-5)
    }
}
