// A blast breaks a destructible projectile in flight: a spit with one 0 percent stage
// that destroys it is removed, and one out of reach flies on.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ProjectileDestructionTests {
    private static func spit() -> Destructible {
        var data = Destructible(
            health: 1, declaredStageCount: 1, isVATSTargetable: false, unknown: 0
        )
        var stage = Destructible.Stage()
        stage.flags = DestructionProgress.destroy
        data.stages = [stage]
        return data
    }

    private static let payload = SpellPayload(
        spell: .plugin(name: "base.esm", objectID: 0x0230), sourcePlugin: "Base.esm",
        caster: .player, entries: [], isHostile: true, ignoresResistance: false,
        projectile: FormID(0x0020), name: "Spit"
    )

    private static func projectile(
        id: Int, at position: SIMD3<Float>, destructible: Bool = true
    ) -> LiveProjectile {
        var profile = ProjectileProfile(
            speed: 1000, gravityFactor: 0, range: 4000, collisionRadius: 2
        )
        profile.destruction = destructible ? spit() : nil
        return LiveProjectile(
            id: id, shooter: .player, profile: profile, payload: .spell(payload),
            launchPosition: position, launchDirection: SIMD3(1, 0, 0), location: nil,
            state: ProjectileFlight.launch(from: position, along: SIMD3(1, 0, 0), profile: profile)
        )
    }

    @Test func aBlastInReachBreaksADestructibleProjectile() {
        let runtime = ProjectileRuntime(settings: .synthetic)
        runtime.live = [
            Self.projectile(id: 1, at: SIMD3(50, 0, 0)),
            Self.projectile(id: 2, at: SIMD3(900, 0, 0))
        ]
        runtime.pendingBlasts = [ProjectileBlast(position: .zero, radius: 200, damage: 10)]
        let ended = runtime.advance(by: 0)
        #expect(ended.map(\.outcome) == [.destroyed])
        #expect(runtime.live.map(\.id) == [2])
        #expect(runtime.pendingBlasts.isEmpty)
    }

    @Test func aProjectileWithoutStagesTakesNoDamage() {
        var plain = Self.projectile(id: 3, at: .zero, destructible: false)
        let blasts = [ProjectileBlast(position: .zero, radius: 200, damage: 10)]
        #expect(ProjectileRuntime.blastStages(blasts, on: &plain).isEmpty)
        var spit = Self.projectile(id: 4, at: .zero)
        #expect(ProjectileRuntime.blastStages(blasts, on: &spit).count == 1)
        #expect(spit.destruction.isDestroyed)
    }
}
