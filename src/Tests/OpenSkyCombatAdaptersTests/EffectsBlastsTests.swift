// The effects world shows explosions, lights, and health cues, and places effects on actors.

import Foundation
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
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
        #expect(adapter.applyExplosionDamage(10, to: Self.actor, from: .player))
        #expect(adapter.applyExplosionDamage(10, to: Self.actor, from: Self.light))
        #expect(host.fakeCombat.applyHealthDamageCalls.map(\.attacker) == [.player, nil])
        #expect(!adapter.placeExplosionHazard(Self.light, at: .zero, cause: nil))
        adapter.playExplosionSound(Self.light, at: .zero)
        adapter.startExplosionImageSpace(Self.light, strength: 1, target: nil, model: nil)
    }

    /// An object that made the blast is no aggressor and no cause.
    @Test func anExplosionsHitGoesToTheScripts() {
        let runtime = FakePapyrusWorldRuntimePort()
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.runtime = runtime
        host.fakeScripts.bridge = bridge
        adapter.queueExplosionHit(ScriptHitEvent(target: Self.actor, aggressor: .player))
        adapter.queueExplosionHit(ScriptHitEvent(target: Self.actor, aggressor: Self.light))
        #expect(runtime.queueOnHitCalls.map(\.scriptAggressor) == [.player, nil])
        adapter.passExplosionCause(.player, to: Self.light)
        adapter.passExplosionCause(Self.light, to: Self.light)
        #expect(bridge.setActorCauseCalls.map(\.actor) == [.player])
        #expect(adapter.causeSet(on: .generated(1)) == nil)
        bridge.actorCauseResult = .player
        #expect(adapter.causeSet(on: .generated(1)) == .player)
    }

    /// Only an actor becomes the hazard's creator.
    @Test func aPlacedHazardTakesTheActorToBlame() {
        host.fakeHazardWorld.hazardSpecResult = HazardSpec(
            hazard: Self.light, name: "Fire", spell: nil, radius: 100, lifetime: 0,
            targetInterval: 1, limit: 0, affectsPlayerOnly: false
        )
        #expect(adapter.placeExplosionHazard(Self.light, at: .zero, cause: .player))
        #expect(adapter.placeExplosionHazard(Self.light, at: .zero, cause: Self.actor))
        #expect(host.fakeHazards.spawnCalls.map(\.creator) == [.player, nil])
    }

    @Test func aPlacedObjectBlamesTheCauseAndHasNoOwner() throws {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        host.fakeWorldState.allocateGeneratedKeyResult = .generated(7)
        host.fakeEffects.recordsValue = try EffectRecordStore(plugins: [
            ("base.esm", ESMFixture.plugin(records: []))
        ])
        var placement = ExplosionObjectPlacement(
            base: Self.light, position: .zero, rotation: SIMD3(0, 0, 0.5), cause: .player
        )
        #expect(adapter.placeExplosionObject(placement))
        placement.cause = nil
        #expect(adapter.placeExplosionObject(placement))
        #expect(bridge.setActorCauseCalls.map(\.actor) == [.player])
        #expect(bridge.setActorCauseCalls.map(\.key) == [.generated(7)])
        #expect(bridge.setScriptedOwnerCalls.isEmpty)
        let spawn = host.fakeWorldState.setCalls.first?.component as? ReferenceSpawnState
        #expect(spawn?.placement.rotation == SIMD3(0, 0, 0.5))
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

    /// Alduin breathes from where he flies, not from where his record puts him.
    @Test func theNodesOfAMovingActorStandWhereItIsDrawn() throws {
        let renderer = try #require(FakeRendererPort())
        host.renderer = renderer
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.referenceStateResult = try Self.placedState()
        host.fakeScripts.bridge = bridge
        var head = matrix_identity_float4x4
        head.columns.3 = SIMD4(0, 10, 100, 1)
        let playback = FakeActorAnimationPlaybackPort()
        playback.skeletonPoseResult = SkeletonPose(
            bones: SkeletonBoneIndex(names: ["Root", "Head"]),
            matrices: [matrix_identity_float4x4, head]
        )
        playback.poseParents = [-1, 0]
        host.playbacks[Self.actor] = playback
        let stored = adapter.effectBones(of: Self.actor)["Head"]
        #expect(stored?.columns.3 == SIMD4(0, 10, 100, 1))

        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            position: SIMD3(500, 0, 0), rotation: SIMD3(0, 0, .pi / 2)
        )
        let place = SIMD4<Float>(510, 0, 100, 1)
        let moved = try #require(adapter.effectBones(of: Self.actor)["Head"])
        #expect(simd_distance(moved.columns.3, place) < 1e-3)
        let segments = try #require(adapter.effectBoneSegments(of: Self.actor))
        #expect(simd_distance(segments.segments[0], SIMD3(500, 0, 0)) < 1e-3)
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

        let turn = SIMD3<Float>(0, 0, 0.5)
        arms.transform = MatrixMath.placement(position: .zero, rotation: turn, scale: 2)
        let explosions = host.fakeCombat.explosions
        explosions.specForResult = ExplosionSpec(name: "Blast")
        explosions.detonateResult = ExplosionReport(
            name: "Blast", cause: .spell, position: .zero, damaged: [:], soundsPlayed: 0,
            imageSpaceStrength: nil, hazardPlaced: false
        )
        host.fakeCombat.projectileTargetsResult = [MeleeTarget(key: Self.actor, feet: .zero)]
        var blast = EffectExplosion(explosion: Self.light, actor: Self.actor, caster: .player)
        blast.hand = .right
        adapter.detonateEffectExplosion(blast)
        let rotation = explosions.detonateCalls.first?.origin.rotation ?? .zero
        #expect(simd_distance(rotation, turn) < 1e-5, "the casting hand turns the explosion")
    }

    /// A script holds the last explosion it placed, and can set a cause on it.
    @Test func placeAtMeAnswersTheLastExplosion() throws {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        let explosions = host.fakeCombat.explosions
        explosions.specForResult = ExplosionSpec(name: "Blast")
        explosions.detonateResult = ExplosionReport(
            name: "Blast", cause: .script, position: .zero, damaged: [:], soundsPlayed: 0,
            imageSpaceStrength: nil, hazardPlaced: false
        )
        bridge.referenceStateResult = try Self.placedState()
        let placed = adapter.placeAtMe(Self.light, at: Self.actor, count: 2)
        #expect(placed != nil)
        let made = explosions.detonateCalls.map(\.origin.reference)
        #expect(made.count == 2)
        #expect(made.last == placed)
        #expect(made.first != made.last)
    }

    private static func placedState() throws -> ReferenceState {
        var name = Data()
        name.appendUInt32(0x70)
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x20, data: fields)
        ))
        return ReferenceState(baseline: RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x20),
            isPersistent: true, record: .actor(actor)
        ))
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
