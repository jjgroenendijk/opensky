// A torch hangs on the node its model names and shines from its flame, for the player and for
// an NPC, and a swim takes it off (docs/skyrim/formats/lighting.md#a-light-in-a-hand).

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct EffectsHeldLightsTests {
    private let host = CombatHost()
    private let adapter: EffectsWorldAdapter
    /// Off by default, as a carried light is.
    private static let torch = FormID(0x40)
    private static let fire = FormID(0x41)
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let path = "Weapons\\Torch\\torch.nif"

    /// A flickering torch with radius 512, white, fade 1.5, and movement amplitude 10.
    private static func lightRecord(_ id: FormID, flags: UInt32) -> Data {
        var data = Data()
        data.appendUInt32(240)
        data.appendUInt32(512)
        data.append(contentsOf: [255, 255, 255, 0])
        data.appendUInt32(flags)
        for value: Float in [1, 90, 0, 0.5, 0.5, 10] {
            data.appendFloat32(value)
        }
        data.append(Data(count: 8))
        var fade = Data()
        fade.appendFloat32(1.5)
        return ESMFixture.record(
            "LIGH", formID: id.rawValue,
            data: ESMFixture.field("MODL", ESMFixture.zstring(path))
                + ESMFixture.field("DATA", data) + ESMFixture.field("FNAM", fade)
        )
    }

    init() throws {
        let file = try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup(
            "LIGH", contents: Self.lightRecord(Self.torch, flags: 0x2B)
                + Self.lightRecord(Self.fire, flags: 0x0B)
        ))
        host.fakeEffects.recordsValue = EffectRecordStore(
            plugins: [(name: "base.esm", file: file)]
        )
        host.fakeEffects.lightNodesResult = LightModelNodes(
            parentBone: "SHIELD", light: MatrixMath.translation(SIMD3(0, 29, 1))
        )
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    private func holdTorch() {
        let conditions = FakeInventoryItemConditionsPort()
        conditions.heldLightResult = Self.torch
        host.fakeInventory.itemConditions = conditions
    }

    /// The player in first person, with the hand node at (10, 0, 5).
    private func showArms() throws -> FakeGameSessionPort {
        let renderer = try #require(FakeRendererPort())
        renderer.areFirstPersonArmsVisible = true
        renderer.actorCameraFadeOuts = [0x14: 0.25]
        host.renderer = renderer
        let arms = FakePlayerFirstPersonRigPort()
        arms.animation.animatedBonesByName = ["Shield": MatrixMath.translation(SIMD3(0, 0, 5))]
        arms.transform = MatrixMath.translation(SIMD3(10, 0, 0))
        let session = FakeGameSessionPort()
        session.rigs.playerFirstPersonRig = arms
        host.gameSession = session
        return session
    }

    @Test func thePlayersTorchShinesFromItsFlame() throws {
        holdTorch()
        _ = try showArms()
        let held = try #require(adapter.heldLights().first)
        #expect(adapter.heldLights().count == 1)
        #expect(held.holder == .player)
        #expect(held.model.path == Self.path)
        #expect(held.model.transform.columns.3 == SIMD4(10, 0, 5, 1))
        #expect(held.model.fadeOut == 0.25)
        #expect(held.light.position == SIMD3(10, 29, 6))
        #expect(held.light.radius == 512)
        #expect(held.light.color == SIMD3(repeating: 1.5))
        #expect(held.light.animation?.movementAmplitude == 10)
        #expect(!held.light.castsShadows)
        #expect(adapter.projectileAndFlashLights() == [held.light])
        #expect(adapter.frames.heldLightModels() == [held.model])
    }

    /// The light of a flame hangs on its model's node; a flame without a light gives none.
    @Test func aFlameShinesFromItsLightNode() {
        let place = MatrixMath.translation(SIMD3(10, 0, 5))
        host.fakeEffects.flames = [
            LiveFlame(
                number: 1, model: "flame.nif", transform: place,
                light: .plugin(name: "base.esm", objectID: Self.torch.rawValue), lengthShare: 1
            ),
            LiveFlame(
                number: 2, model: "flame.nif", transform: place, light: nil, lengthShare: 1
            )
        ]
        let lights = adapter.projectileAndFlashLights()
        #expect(lights.map(\.position) == [SIMD3(10, 29, 6)])
        #expect(lights.first?.radius == 512)
    }

    /// The light of a hazard hangs on its model's node, and its end takes the fade away.
    @Test func aHazardShinesUntilItsEndTookTheLight() {
        let spec = HazardSpec(
            hazard: .generated(1), name: "Fire", spell: nil, radius: 1, lifetime: 1,
            targetInterval: 1
        )
        let active = ActiveHazard(
            id: .generated(2), spec: spec, position: SIMD3(10, 0, 5), source: .spawned
        )
        func hazard(light: FormID) -> LiveHazard {
            LiveHazard(number: 1, shown: ShownHazard(active, look: HazardLook(
                model: "fire.nif", light: .plugin(name: "base.esm", objectID: light.rawValue)
            )))
        }
        host.fakeEffects.hazards = [hazard(light: Self.torch)]
        #expect(adapter.projectileAndFlashLights().isEmpty, "a light that is off by default")
        host.fakeEffects.lightNodeResult = host.fakeEffects.lightNodesResult?.light
        var burning = hazard(light: Self.fire)
        host.fakeEffects.hazards = [burning]
        let lights = adapter.projectileAndFlashLights()
        #expect(lights.map(\.position) == [SIMD3(10, 29, 6)])
        #expect(lights.first?.color == SIMD3(repeating: 1.5))
        #expect(lights.first?.radius == 512)
        burning.lightLoss = 1.5
        host.fakeEffects.hazards = [burning]
        #expect(adapter.projectileAndFlashLights().isEmpty)
    }

    @Test func aSwimTakesTheTorchOff() throws {
        holdTorch()
        let session = try showArms()
        let walk = FakeWalkPort()
        walk.isSwimming = true
        session.walkController = walk
        #expect(adapter.heldLights().isEmpty)
        walk.isSwimming = false
        #expect(adapter.heldLights().count == 1)
    }

    @Test func anEmptyHandOrAnUnknownModelShowsNothing() throws {
        _ = try showArms()
        #expect(adapter.heldLights().isEmpty)
        holdTorch()
        host.fakeEffects.lightNodesResult = nil
        #expect(adapter.heldLights().isEmpty)
        host.fakeEffects.lightNodesResult = LightModelNodes(
            parentBone: "NoSuchNode", light: matrix_identity_float4x4
        )
        #expect(adapter.heldLights().isEmpty)
    }

    /// An NPC's light is steady, and a model that names no node hangs on the actor's root.
    @Test func anNPCsTorchIsSteady() throws {
        holdTorch()
        host.fakeEffects.lightNodesResult = LightModelNodes(
            parentBone: nil, light: matrix_identity_float4x4
        )
        var observed = CombatActorObservation(key: Self.actor, feet: SIMD3(1, 2, 3))
        host.fakeActorWorld.combatActorsResult = [observed]
        host.fakeActorWorld.combatActorResult = observed
        #expect(adapter.heldLights().isEmpty, "no resident reference")
        var name = Data()
        name.appendUInt32(0x70)
        let placed = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x20,
            data: ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        )))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x20), isPersistent: true, record: .reference(placed)
        )
        let held = try #require(adapter.heldLights().first)
        #expect(held.holder == Self.actor)
        #expect(held.light.position == SIMD3(1, 2, 3))
        #expect(held.light.animation == nil)
        observed.isSwimming = true
        host.fakeActorWorld.combatActorsResult = [observed]
        #expect(adapter.heldLights().isEmpty)
    }
}
