// A cone casts its spell on an activator it reaches and pushes a loose body, each once,
// sends OnHit to a trigger volume on every step, checks a keyed trigger, and sets off runes.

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
        #expect(world.scriptHits.count > 1, "one OnHit on every step the cone overlaps")
        #expect(world.scriptHits.allSatisfy { $0.target == Self.trigger })
        #expect(impulseWorld.impulses.count == 1)
    }

    private static func coneProfile() -> ProjectileProfile {
        var profile = ProjectileProfile(
            speed: 1000, gravityFactor: 0, range: 400, collisionRadius: 2
        )
        profile.isCone = true
        profile.coneSpread = 10
        return profile
    }

    private static func run(
        _ runtime: ProjectileRuntime, payload: SpellPayload = conePayload()
    ) {
        _ = runtime.fire(ProjectileShot(profile: coneProfile(), payload: .spell(payload)))
        for _ in 0 ..< 60 {
            _ = runtime.advance(by: 1.0 / 60)
        }
    }

    /// A `PlayerKeyword` trigger gets no OnHit from a spell without the keyword; it takes
    /// the spell as any activator does.
    @Test func aKeyedTriggerNeedsTheKeywordForOnHit() {
        for hasKeyword in [false, true] {
            let world = FakeProjectileWorld()
            let impulseWorld = FakeImpulseWorld()
            var trigger = ConeObject(
                key: Self.trigger, reference: FormID(0x31), bounds: Self.box(at: 300),
                kind: .hitEventOnly
            )
            trigger.keyword = .generated(40)
            trigger.takesSpell = true
            impulseWorld.cones = [trigger]
            var payload = Self.conePayload()
            let effect = ReferenceKey.generated(41)
            payload.keywordForms = [payload.spell, effect]
            if hasKeyword {
                impulseWorld.formsWithKeyword = [effect]
            }
            let runtime = ProjectileRuntime(settings: .synthetic, world: world)
            runtime.explosions = ExplosionRuntime(world: impulseWorld)
            withExtendedLifetime(impulseWorld) { Self.run(runtime, payload: payload) }
            #expect(world.scriptHits.isEmpty == !hasKeyword)
            #expect(world.spellHits.count == (hasKeyword ? 0 : 1))
        }
    }

    /// A cone through a placed rune sends the rune an OnHit and sets it off.
    @Test func aConeThroughARuneSetsItOff() {
        let world = FakeProjectileWorld()
        let impulseWorld = FakeImpulseWorld()
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        runtime.explosions = ExplosionRuntime(world: impulseWorld)
        var runeProfile = ProjectileProfile(speed: 0, gravityFactor: 0, collisionRadius: 10)
        runeProfile.isOnTriggerLayer = true
        let rune = ReferenceKey.generated(50)
        runtime.loadPlacedRunes(
            [PlacedRuneSpec(
                key: rune, profile: runeProfile, position: SIMD3(250, 0, 0), ownerFaction: nil
            )],
            in: .interior(FormID(0x20))
        )
        withExtendedLifetime(impulseWorld) { Self.run(runtime) }
        #expect(world.scriptHits.map(\.target) == [rune])
        #expect(!runtime.live.contains { $0.isPlaced })
    }
}

@MainActor
struct ProjectileWorldDefaultsTests {
    /// A world without objects finds none in a cone.
    @Test func aWorldWithoutObjectsFindsNoneInACone() {
        let bounds = ModelBounds(min: SIMD3(repeating: -1), max: SIMD3(repeating: 1))
        #expect(FakeExplosionWorld().coneObjects(overlapping: bounds).isEmpty)
        #expect(!FakeExplosionWorld().formsHaveKeyword([.player], keyword: .generated(1)))
    }

    /// A blast with a copied cause does its damage in a world that keeps no blame.
    @Test func aWorldWithoutBlameStillTakesTheBlast() throws {
        let world = FakeExplosionWorld()
        world.targets = [MeleeTarget(key: ExplosionOriginTests.npc, feet: .zero)]
        let runtime = try ExplosionRuntime(
            records: ExplosionRuntimeTests.records(), itemPlugin: ExplosionRuntimeTests.plugin,
            world: world
        )
        runtime.detonate(
            ExplosionSpec(name: "Blast", damage: 40, radius: 200, model: "fx/blast.nif"),
            at: .zero, cause: .script,
            origin: ExplosionOrigin(cause: .player)
        )
        #expect(world.damage[ExplosionOriginTests.npc] != nil)
    }

    /// A spell that lands on stone places the hazard its stone impact's `NAM2` names.
    @Test func aSpellLandingPlacesItsImpactHazard() throws {
        let (runtime, world) = try ProjectileImpactFixture.runtime(impactFields: [
            ("NAM2", ESMFixture.u32(0x500))
        ])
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
