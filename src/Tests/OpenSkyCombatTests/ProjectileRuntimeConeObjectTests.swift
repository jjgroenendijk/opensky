// A cone casts its spell on an activator it reaches, sends OnHit to a trigger volume,
// and pushes a loose body, each once.

@testable import OpenSkyAudio
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ProjectileRuntimeConeObjectTests {
    private static let lever = ReferenceKey.generated(21)
    private static let trigger = ReferenceKey.generated(22)

    private static func box(at x: Float) -> ModelBounds {
        ModelBounds(min: SIMD3(x - 10, -10, -10), max: SIMD3(x + 10, 10, 10))
    }

    private static func conePayload() -> SpellPayload {
        SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "Base.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: nil, name: "Unrelenting Force"
        )
    }

    @Test func aConeCastsOnObjectsSendsOnHitToTriggersAndPushesBodies() {
        let world = FakeProjectileWorld()
        let impulseWorld = FakeImpulseWorld()
        impulseWorld.cones = [
            ConeObject(
                key: Self.lever,
                reference: FormID(0x30),
                bounds: Self.box(at: 200),
                kind: .spellTarget
            ),
            ConeObject(
                key: Self.trigger,
                reference: FormID(0x31),
                bounds: Self.box(at: 300),
                kind: .hitEventOnly
            )
        ]
        impulseWorld.bodies = [ImpulseBody(
            key: .generated(23), reference: FormID(0x32), position: SIMD3(250, 0, 0),
            mass: 2, boundingRadius: 10, kind: .clutter
        )]
        let explosions = ExplosionRuntime(world: impulseWorld)
        explosions.impulses = ImpulseRuntime(world: impulseWorld)
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        runtime.explosions = explosions
        var profile = ProjectileProfile(
            speed: 1000, gravityFactor: 0, range: 400, collisionRadius: 2
        )
        profile.isCone = true
        profile.coneSpread = 10
        profile.impactForce = 1
        _ = runtime.fire(ProjectileShot(profile: profile, payload: .spell(Self.conePayload())))
        for _ in 0 ..< 60 {
            _ = runtime.advance(by: 1.0 / 60)
        }

        #expect(world.spellHits.count == 1)
        #expect(world.scriptHits.map(\.target) == [Self.trigger])
        #expect(impulseWorld.impulses.count == 1)
    }
}

@MainActor
struct ProjectileWorldDefaultsTests {
    /// A world without objects finds none in a cone.
    @Test func aWorldWithoutObjectsFindsNoneInACone() {
        let bounds = ModelBounds(min: SIMD3(repeating: -1), max: SIMD3(repeating: 1))
        #expect(FakeExplosionWorld().coneObjects(overlapping: bounds).isEmpty)
    }

    /// A spell that lands on stone places the hazard its stone impact's `NAM2` names.
    @Test func aSpellLandingPlacesItsImpactHazard() throws {
        let impact = try Impact(record: ESMFixture.record("IPCT", formID: 0x300, fields: [
            ("NAM2", ESMFixture.u32(0x500))
        ]))
        let dataSet = ImpactDataSet(
            formID: FormID(0x400), editorID: nil,
            entries: [ImpactDataSet.Entry(material: FormID(1), impact: FormID(0x300))]
        )
        let world = FakeProjectileWorld()
        world.wall = FakeProjectileWorld.Wall(x: 300, reference: FormID(0x20), material: FormID(1))
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        runtime.impacts = MeleeImpactResolver(footsteps: FootstepStore(
            sets: [], footsteps: [], impactDataSets: [dataSet], impacts: [impact]
        ))
        var payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "Base.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: nil, name: "Fire Rune"
        )
        payload.impactDataSet = FormID(0x400)
        let profile = ProjectileProfile(
            speed: 1000,
            gravityFactor: 0,
            range: 4000,
            collisionRadius: 2
        )
        _ = runtime.fire(ProjectileShot(profile: profile, payload: .spell(payload)))
        for _ in 0 ..< 60 {
            _ = runtime.advance(by: 1.0 / 60)
        }
        #expect(world.impactHazards == [FormID(0x500)])
    }
}
