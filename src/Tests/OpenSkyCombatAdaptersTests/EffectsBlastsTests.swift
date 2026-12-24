// The effects world shows explosions, lights, and health cues, and places effects on actors.

import Foundation
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct EffectsBlastsTests {
    private let host = CombatHost()
    private let adapter: EffectsWorldAdapter

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let light = ReferenceKey.plugin(name: "base.esm", objectID: 0x40)

    init() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [])
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    @Test func explosionsReachTheHazardsAndCombat() {
        host.fakeHazardWorld.hazardCandidatesResult = [MeleeTarget(key: Self.actor, feet: .zero)]
        host.fakeCombat.applyHealthDamageResult = true
        #expect(adapter.explosionTargets().map(\.key) == [Self.actor])
        #expect(adapter.explosionViewer() == nil)
        #expect(!adapter.isKillCamPlaying)
        host.fakeCinematicCamera.isPlaying = true
        #expect(adapter.isKillCamPlaying)
        #expect(adapter.applyExplosionDamage(10, to: Self.actor))
        #expect(!adapter.placeExplosionHazard(Self.light, at: .zero))
        adapter.playExplosionSound(Self.light, at: .zero)
        adapter.startExplosionImageSpace(Self.light, strength: 1, target: nil, model: nil)
    }

    @Test func aGhostIsNoTargetAndThePlayerAlwaysIs() {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.actorFlagsResult = [.ghost]
        host.fakeScripts.bridge = bridge
        host.fakeHazardWorld.hazardCandidatesResult = [
            MeleeTarget(key: Self.actor, feet: .zero), MeleeTarget(key: .player, feet: .zero)
        ]
        #expect(adapter.explosionTargets().map(\.key) == [.player])
        bridge.actorFlagsResult = []
        #expect(adapter.explosionTargets().map(\.key) == [Self.actor, .player])
    }

    @Test func withoutARaceANewMembraneReplacesTheOld() {
        #expect(!adapter.stacksMembranes(on: Self.actor))
    }

    @Test func anExplosionEnchantmentGoesToMagic() {
        host.fakeMagicWorld.castEnchantmentResult = [Self.actor]
        let reached = adapter.castExplosionEnchantment(Self.light, from: .player, on: [Self.actor])
        #expect(reached == [Self.actor])
        #expect(host.fakeMagicWorld.castEnchantmentCalls.count == 1)
    }

    @Test func modelsAndLightsGoToTheEffects() {
        host.fakeEffects.explosionModelStateResult = .loading
        #expect(adapter.explosionModelState("Effects/Blast.nif") == .loading)
        adapter.showExplosionModel("Effects/Blast.nif", at: SIMD3(1, 2, 3), seconds: 3)
        adapter.showExplosionLight(Self.light, at: .zero, seconds: 1.5)
        adapter.showMuzzleFlash(ProjectileVisuals(), at: .zero, along: SIMD3(1, 0, 0))
        #expect(host.fakeEffects.showModelCalls.count == 1)
        let flash = host.fakeEffects.addFlashLightCalls.first
        #expect(flash?.duration == 1.5)
        #expect(flash?.replacesFade == true)
        #expect(host.fakeEffects.showMuzzleFlashCalls.count == 1)
    }

    @Test func anUnknownLightRendersNothing() {
        #expect(adapter.renderLight(Self.light, at: .zero, strength: 1) == nil)
        #expect(adapter.projectileAndFlashLights().isEmpty)
        #expect(adapter.blasts.projectileModels().isEmpty)
        adapter.playExplosionImpact(Self.light, at: .zero)
    }

    /// A beam draws its model unscaled, with its length for the stretch, and faded by its alpha,
    /// and an
    /// unknown light gives it no light.
    @Test func aBeamDrawsItsModelAtTheHand() {
        var beam = LightningBeam(
            model: "Effects/Beam.nif", light: Self.light, caster: Self.actor, node: nil,
            origin: SIMD3(1, 2, 3), direction: SIMD3(0, 1, 0), length: 1024,
            fullTime: 0, fade: 2
        )
        beam.elapsed = 1
        host.fakeEffects.beams = [beam]
        let models = adapter.blasts.projectileModels()
        #expect(models.map(\.path) == ["Effects/Beam.nif"])
        #expect(models.first?.fadeOut == 0.5)
        #expect(abs(simd_length(models.first?.transform.columns.1 ?? .zero) - 1) < 0.001)
        #expect(models.first?.beamLength == 1024)
        host.fakeMagicWorld.aimDirectionResult = SIMD3(0, 0, 1)
        #expect(adapter.beamAim(of: Self.actor) == SIMD3(0, 0, 1))
        #expect(adapter.projectileAndFlashLights().isEmpty)
    }

    /// An actor that looks east has its model's +Y axis along world +X.
    @Test func anEffectTurnsWithTheActorsHeading() throws {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero, heading: .pi / 2
        )
        let transform = try #require(adapter.effectTransform(of: Self.actor))
        #expect(simd_distance(transform.columns.1, SIMD4(1, 0, 0, 0)) < 1e-5)
    }

    @Test func effectsPlaceOnActorsFromTheirObservation() {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: SIMD3(1, 2, 3)
        )
        let transform = adapter.effectTransform(of: Self.actor)
        #expect(transform?.columns.3 == SIMD4(1, 2, 3, 1))
        #expect(adapter.effectTransform(of: .player) == nil)
        #expect(adapter.effectBones(of: Self.actor).isEmpty)
        #expect(adapter.effectBones(of: .player).isEmpty, "no player body yet")
        #expect(adapter.effectCamera == nil)
        #expect(adapter.membraneTarget(of: .player) == .player)
        #expect(adapter.membraneTarget(of: Self.actor) == .actor(0x20))
    }

    @Test func inFirstPersonThePlayersNodesAreTheArms() throws {
        let renderer = try #require(FakeRendererPort())
        renderer.areFirstPersonArmsVisible = true
        host.renderer = renderer
        let session = FakeGameSessionPort()
        let arms = FakePlayerFirstPersonRigPort()
        var node = matrix_identity_float4x4
        node.columns.3 = SIMD4(0, 0, 1, 1)
        arms.animation.animatedBonesByName = ["NPC R MagicNode [RMag]": node]
        var placement = matrix_identity_float4x4
        placement.columns.3 = SIMD4(10, 0, 0, 1)
        arms.transform = placement
        session.rigs.playerFirstPersonRig = arms
        host.gameSession = session
        let bones = adapter.effectBones(of: .player)
        #expect(bones["NPC R MagicNode [RMag]"]?.columns.3 == SIMD4(10, 0, 1, 1))
    }

    @Test func healthCuesResetTheEffects() {
        adapter.resetHealthCues()
        adapter.fadeOutHealthCues()
        #expect(host.fakeEffects.resetHealthCuesCallCount == 2)
        adapter.removeWeatherEffects()
        #expect(host.fakeEffects.removeWeatherEffectsCallCount == 1)
        adapter.detonateEffectExplosion(Self.light, at: .zero)
    }
}
