// The effects world forwards a blast's sight line, objects, object damage, and placed
// object, and a body's destruction damage; runes show their projectile's look, and debris
// draws faded over the end of its life.

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct EffectsDestructionWitnessTests {
    private let host = CombatHost()
    private let adapter: EffectsWorldAdapter
    private let bridge = FakePapyrusWorldStateBridgePort()

    private static let barrel = ReferenceKey.plugin(name: "base.esm", objectID: 0x50)
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [])
        host.fakeScripts.bridge = bridge
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    @Test func aWallOnTheLineGivesItsDistance() {
        host.fakeCombat.sweepProjectileResult = ShapeSweepHit(
            reference: FormID(0x60), distance: 30, position: .zero, normal: SIMD3(-1, 0, 0),
            startsOverlapping: false, material: nil
        )
        #expect(adapter.explosionObstruction(from: .zero, to: SIMD3(100, 0, 0)) == 30)
        #expect(adapter.explosionObstruction(from: .zero, to: SIMD3(0.5, 0, 0)) == nil)
    }

    @Test func objectDamageGoesToTheScriptBridge() {
        bridge.damageDestructibleResult = true
        #expect(adapter.applyDestructionDamage(5, to: Self.barrel, by: nil))
        #expect(adapter.applyPhysicsDestruction(6, to: Self.barrel))
        #expect(bridge.damageDestructibleCalls.count == 2)
        #expect(adapter.explosionObjects(within: 100, of: .zero).isEmpty)
        #expect(adapter.explosionObjects(within: 0, of: .zero).isEmpty)
    }

    /// The bridge fake answers one state, so an object that is destroyed already is no new act.
    @Test func onlyAFreshDestructionIsAnActOfThePlayer() {
        var state = ScriptedReferenceState()
        bridge.scriptedStateResult = state
        #expect(!adapter.applyDestructionDamage(5, to: Self.barrel, by: .player))
        state.setFlag(ScriptedStateName.destroyed, true)
        bridge.scriptedStateResult = state
        #expect(!adapter.applyDestructionDamage(5, to: Self.barrel, by: .player))
        #expect(host.fakeStoryWorld.notePlayerActCalls.isEmpty)
    }

    /// A destroyed or a disabled object takes no hit.
    @Test func aBlastFindsTheObjectsThatAreStillThere() throws {
        var name = Data()
        name.appendUInt32(0x70)
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        let placed = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x50, data: fields)
        ))
        let entry = RuntimeReferenceEntry(
            key: Self.barrel, formID: FormID(0x50), isPersistent: true, record: .reference(placed)
        )
        let scene = FakeCellScenePort()
        scene.referencesValue = RuntimeReferenceIndex(entries: [entry])
        host.fakeStreamer.interiorScene = scene
        var state = ReferenceState(baseline: entry)
        bridge.referenceStateResult = state
        bridge.scriptedStateResult = ScriptedReferenceState()
        let found = { (radius: Float) in
            adapter.explosionObjects(within: radius, of: SIMD3(50, 0, 0)).map(\.key)
        }
        #expect(found(100) == [Self.barrel])
        #expect(found(10).isEmpty, "out of reach")
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.destroyed: true]
        )
        #expect(found(100).isEmpty, "destroyed")
        bridge.scriptedStateResult = ScriptedReferenceState()
        state.enableState = .disabled
        bridge.referenceStateResult = state
        #expect(found(100).isEmpty, "disabled")
    }

    @Test func anUnknownPlacedObjectIsNotMade() {
        let placement = ExplosionObjectPlacement(base: Self.barrel, position: .zero)
        #expect(!adapter.placeExplosionObject(placement))
    }

    /// A `PROJ` placed object flies from the blast along the placement's facing, with
    /// the explosion's base as its shooter.
    @Test func aProjectilePlacedObjectIsLaunched() throws {
        var data = Data()
        data.appendUInt16(0)
        data.appendUInt16(0x01)
        data.appendUInt32(Float(0).bitPattern)
        data.appendUInt32(Float(3000).bitPattern)
        data.appendUInt32(Float(4000).bitPattern)
        data.append(Data(count: 0x50 - data.count))
        let file = try ESMFixture.plugin(records: [ESMFixture.record(
            "PROJ", formID: 0x0700, data: ESMFixture.field("DATA", data)
        )])
        host.fakeCombat.items = ItemDefinitionStore(file: file)
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [("base.esm", file)])
        let archery = FakeArcheryRuntimePort()
        host.fakeCombat.archery = archery
        let base = ReferenceKey.plugin(name: "base.esm", objectID: 0x0700)
        let placement = ExplosionObjectPlacement(
            base: base, position: SIMD3(1, 2, 3),
            rotation: ExplosionObjectPlacement.rotation(facing: SIMD3(1, 0, 0))
        )

        #expect(!adapter.placeExplosionObject(placement))

        let shot = try #require(archery.projectiles.fireCalls.first)
        #expect(shot.shooter.key == base)
        #expect(shot.shooter.origin == SIMD3(1, 2, 3))
        #expect(simd_distance(shot.shooter.aim, SIMD3(1, 0, 0)) < 0.0001)
        #expect(shot.shot.profile.speed == 3000)
        #expect(shot.shot.payload.arrow?.spendsAmmunition == false)
    }

    @Test func aBlastOnAnActorWithoutASpecDoesNothing() {
        adapter.detonateEffectExplosion(EffectExplosion(
            explosion: Self.barrel, actor: Self.actor, caster: .player
        ))
        #expect(host.fakeCombat.explosions.detonateCalls.isEmpty)
    }

    @Test func aBlastOnAnActorGoesOffAboveItsFeet() {
        let fake = host.fakeCombat.explosions
        fake.specForResult = ExplosionSpec(name: "Blast", damage: 10, radius: 100)
        fake.detonateResult = ExplosionReport(
            name: "Blast", cause: .spell, position: .zero, damaged: [:], soundsPlayed: 0,
            imageSpaceStrength: nil, hazardPlaced: false
        )
        host.fakeCombat.projectileTargetsResult = [MeleeTarget(
            key: Self.actor,
            feet: SIMD3(1, 2, 3)
        )]
        var blast = EffectExplosion(
            explosion: Self.barrel, actor: Self.actor, caster: .player
        )
        adapter.detonateEffectExplosion(blast)
        blast.radius = 220
        blast.isHostile = false
        blast.hand = .right
        adapter.detonateEffectExplosion(blast)
        #expect(fake.detonateCalls.first?.origin.shooter == .player)
        #expect(fake.detonateCalls.map(\.spec.radius) == [100, 220])
        #expect(fake.detonateCalls.map(\.spec.isHostile) == [true, false])
        #expect(fake.detonateCalls.last?.origin.rotation == .zero, "the caster has no node")
    }

    @Test func aRuneWithoutItemDataShowsNothing() {
        host.fakeMagic.runeMarkers = [
            RuneMarker(position: SIMD3(1, 2, 3), projectile: FormID(0x70), isLit: true)
        ]
        #expect(adapter.frameLooks.extraModels().isEmpty)
        #expect(adapter.projectileAndFlashLights().isEmpty)
    }

    /// A physics piece halfway through its last-second fade draws half faded.
    @Test func aFadingDebrisPieceDrawsHalfFaded() {
        var piece = DebrisPiece(
            path: "shard.nif", position: .zero, rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: 1, isPhysics: true, lifetime: 90, fadeSeconds: 1
        )
        piece.age = 89.5
        host.fakeCombat.explosions.debris = [piece]
        let models = adapter.frameLooks.extraModels()
        #expect(models.map(\.path) == ["shard.nif"])
        #expect(abs((models.first?.alphaFade ?? 0) - 0.5) < 0.001)
        #expect(models.first?.fadeOut == 0)
    }
}
