// One launch of a flame: its rays hit at once, each target is hit once, and one impact shows
// (docs/skyrim/magic/flame-spells.md#launches).

import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ProjectileFlameTests {
    private let world = FakeProjectileWorld()
    private static let victim = ReferenceKey.plugin(name: "base.esm", objectID: 0x0900)
    private static let barrel = FormID(0x0030)
    private static let ahead = SIMD3<Float>(1, 0, 0)

    private func launch(rays: [SIMD3<Float>] = [ahead, ahead, ahead, ahead]) -> Float {
        var payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x0230), sourcePlugin: "Base.esm",
            caster: .player,
            entries: [MagicItemEffect(
                effect: FormID(0x0012), magnitude: 8, area: 0, duration: 0,
                conditions: ConditionList()
            )],
            isHostile: true, ignoresResistance: false, projectile: FormID(0x0020), name: "Flames"
        )
        payload.destructionDamage = ObjectHealthDamage(own: 8)
        let profile = ProjectileProfile(
            speed: 1000, gravityFactor: 0, range: 768, collisionRadius: 2
        )
        return ProjectileRuntime(settings: .synthetic, world: world).launchFlame(
            .spell(profile: profile, payload: payload), from: world.shooter, rays: rays
        )
    }

    @Test func nothingInReachIsAFullFlame() {
        #expect(launch() == 1)
        #expect(world.impacts.isEmpty)
    }

    /// The rays start 64 units behind the hand: a wall 128 ahead is a quarter of 768 away.
    @Test func aWallShortensTheFlameAndIsDamagedOnce() {
        world.wall = .init(x: 128, reference: Self.barrel)
        #expect(abs(launch() - 0.25) < 0.001)
        #expect(world.objectDamage == [Self.barrel: 8])
    }

    @Test func anActorIsHitOnceByAllRays() {
        world.targets = [MeleeTarget(key: Self.victim, feet: SIMD3(200, 0, -60))]
        #expect(launch() < 1)
        #expect(world.spellHits.count == 1)
        #expect(world.scriptHits.count <= 1)
    }

    /// A ghost, or the mount under the player, does not stop a flame.
    @Test func aFlamePassesWhatTheWorldNames() {
        world.targets = [MeleeTarget(key: Self.victim, feet: SIMD3(200, 0, -60))]
        world.flamesPass = [Self.victim]
        #expect(launch() == 1)
        #expect(world.spellHits.isEmpty)
    }
}
