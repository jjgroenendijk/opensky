// A launched hazard goes to the hazards with the next hazard key, and a cone finds the
// spell targets and trigger volumes it overlaps.

import Foundation
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct EffectsConeAndLaunchTests {
    private let host = CombatHost()
    private let adapter: EffectsWorldAdapter

    private static let fire = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x500)
    private static let trigger = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x210)
    private static let lever = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x211)
    private static let box = ModelBounds(min: SIMD3(-10, -10, -10), max: SIMD3(10, 10, 10))

    init() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    @Test func aLaunchedHazardSpawnsWithItsLaunch() {
        let payload = SpellPayload(
            spell: .plugin(name: "skyrim.esm", objectID: 0x600), sourcePlugin: "Skyrim.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: nil, name: "Fire Rune"
        )
        let launch = HazardLaunch(payload: payload)
        #expect(!adapter.placeLaunchedHazard(Self.fire, at: .zero, launch: launch))
        host.fakeHazardWorld.hazardSpecResult = HazardSpec(
            hazard: Self.fire, name: "Fire", spell: nil, radius: 10, lifetime: 5,
            targetInterval: 1
        )
        host.fakeHazards.spawnResult = true
        #expect(adapter.placeLaunchedHazard(Self.fire, at: .zero, launch: launch))
        #expect(!adapter.spawnLaunchedHazard(Self.fire, on: Self.trigger, launch: launch))
        #expect(host.fakeHazards.spawnCalls.map(\.launch) == [launch])
    }

    @Test func aConeFindsTriggerVolumesOnce() {
        let volume = TriggerVolume(
            reference: Self.trigger, formID: FormID(0x210), transform: matrix_identity_float4x4,
            geometry: .box(halfExtents: SIMD3(10, 10, 10)), bounds: Self.box
        )
        host.fakeStreamer.collision.triggerCandidatesResult = [volume, volume]
        let objects = adapter.coneObjects(overlapping: Self.box)
        #expect(objects.map(\.key) == [Self.trigger])
        #expect(objects.map(\.kind) == [.hitEventOnly])
    }

    /// Any of the spell's forms with the keyword passes; no bridge, no keyword.
    @Test func theSpellOrAnEffectCarriesTheKeyword() {
        let keyword = ReferenceKey.generated(40)
        #expect(!adapter.formsHaveKeyword([Self.fire], keyword: keyword))
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.formHasKeywordResult = true
        host.fakeScripts.bridge = bridge
        #expect(adapter.formsHaveKeyword([Self.fire], keyword: keyword))
        #expect(!CombatWorldAdapter(game: host).movement.isRagdolling(Self.fire))
    }

    @Test func withoutPlacedRecordsNoShapeIsASpellTarget() {
        host.fakeStreamer.collision.collisionCandidatesResult = [StaticCollisionShape(
            reference: FormID(0x211), transform: matrix_identity_float4x4,
            geometry: .box(halfExtents: SIMD3(10, 10, 10)), bounds: Self.box
        )]
        #expect(adapter.coneObjects(overlapping: Self.box).isEmpty)
    }

    /// Two shapes of one activator make one target, its box the union of both.
    @Test func anActivatorsShapesMakeOneSpellTarget() throws {
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("ACTI", contents: ESMFixture.record(
                    "ACTI", formID: 0x300, data: Data()
                ))
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
        let reference = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x211,
            data: ESMFixture.field("NAME", ESMFixture.u32(0x300)) + ESMFixture.field(
                "DATA",
                Data(count: 24)
            )
        )))
        host.fakeStreamer.referenceEntryFormIDResult = RuntimeReferenceEntry(
            key: Self.lever, formID: FormID(0x211), isPersistent: false,
            record: .reference(reference)
        )
        let far = ModelBounds(min: SIMD3(10, 10, 10), max: SIMD3(30, 30, 30))
        host.fakeStreamer.collision.collisionCandidatesResult = [Self.box, far].map { bounds in
            StaticCollisionShape(
                reference: FormID(0x211), transform: matrix_identity_float4x4,
                geometry: .box(halfExtents: SIMD3(10, 10, 10)), bounds: bounds
            )
        }
        let objects = adapter.coneObjects(overlapping: Self.box)
        #expect(objects.map(\.key) == [Self.lever])
        #expect(objects.first?.bounds.max == SIMD3(30, 30, 30))
        #expect(objects.first?.kind == .spellTarget)
    }

    /// Face-caster art aims at an actor's middle, or at a dead actor's feet.
    @Test func anActorsCentreIsHalfItsHeightUpUnlessDead() {
        #expect(adapter.effectCentre(of: Self.fire) == nil)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.fire, feet: SIMD3(1, 2, 3), capsule: PlayerCapsule(
                radius: 20,
                height: 120,
                eyeHeight: 100
            )
        )
        #expect(adapter.effectCentre(of: Self.fire) == SIMD3(1, 2, 63))
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.fire, feet: SIMD3(1, 2, 3), isDead: true
        )
        #expect(adapter.effectCentre(of: Self.fire) == SIMD3(1, 2, 3))
    }
}
