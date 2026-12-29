// What the `OnHit` of a projectile names, and the way a spell reports to the runes
// (docs/skyrim/magic/spell-hit-events.md#the-projectile-event).

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import Testing

@MainActor
struct ProjectileHitEventTests {
    private static let spell = ReferenceKey.plugin(name: "base.esm", objectID: 0x600)
    private static let target = ReferenceKey.generated(3)

    private static func payload(isHostile: Bool) -> SpellPayload {
        SpellPayload(
            spell: spell, sourcePlugin: "Base.esm", caster: .player, entries: [],
            isHostile: isHostile, ignoresResistance: false, projectile: nil, name: "Bolt"
        )
    }

    private static func live(
        _ profile: ProjectileProfile, isHostile: Bool = true
    ) -> LiveProjectile {
        LiveProjectile(
            id: 1, shooter: .player, profile: profile,
            payload: .spell(payload(isHostile: isHostile)), launchPosition: .zero,
            launchDirection: SIMD3(1, 0, 0), location: nil,
            state: ProjectileFlightState(position: .zero, velocity: .zero)
        )
    }

    @Test func theEventNamesTheSpellOrTheDefaultWeaponOfTheProjectile() {
        var profile = ProjectileProfile(speed: 1000, gravityFactor: 0, collisionRadius: 2)
        let plain = Self.live(profile).hitEvent(on: Self.target)
        #expect(plain.source == nil)
        #expect(plain.magicSource == Self.spell)
        #expect(!plain.isNonHostile)
        profile.defaultWeapon = FormID(0x77)
        let named = Self.live(profile, isHostile: false).hitEvent(on: Self.target)
        #expect(named.source == FormID(0x77))
        #expect(named.isNonHostile)
    }

    @Test func aSpellProjectileAndAFlameReportTheirWay() {
        let world = FakeProjectileWorld()
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        let profile = ProjectileProfile(
            speed: 600, gravityFactor: 0, range: 300, collisionRadius: 5
        )
        _ = runtime.fire(ProjectileShot(
            profile: profile, payload: .spell(Self.payload(isHostile: true))
        ))
        _ = runtime.advance(by: 1.0 / 60)
        #expect(world.runeTouches.first?.radius == 5)
        #expect(world.runeTouches.first.map { $0.to.x > $0.from.x } == true)

        let before = world.runeTouches.count
        runtime.launchFlame(
            ProjectileShot(profile: profile, payload: .spell(Self.payload(isHostile: true))),
            from: world.projectileShooter, rays: [SIMD3(1, 0, 0), SIMD3(0, 1, 0)]
        )
        #expect(world.runeTouches.dropFirst(before).map(\.radius) == [0, 0])
    }
}
