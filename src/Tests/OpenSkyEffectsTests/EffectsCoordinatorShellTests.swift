// The effects shell without a renderer: the player settings it follows, the blood
// settings it reads, the low-health cues, effect anchors, and spell hits over
// records that name nothing.

import Foundation
@testable import OpenSkyEffects
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class PointWorld: EffectsWorld {
    var detonations: [(ReferenceKey, SIMD3<Float>)] = []

    var effectCamera: VisualEffectRuntime.CameraPose? {
        nil
    }

    func effectTransform(of _: ReferenceKey) -> float4x4? {
        EffectsCoordinator.translation(SIMD3(1, 2, 3))
    }

    func membraneTarget(of _: ReferenceKey) -> MembraneTarget? {
        nil
    }

    func detonateEffectExplosion(_ explosion: ReferenceKey, at position: SIMD3<Float>) {
        detonations.append((explosion, position))
    }

    private(set) var blasts: [EffectExplosion] = []

    func detonateEffectExplosion(_ blast: EffectExplosion) {
        blasts.append(blast)
    }

    func beamAim(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }
}

@MainActor
struct EffectsCoordinatorShellTests {
    private static let target = ReferenceKey.plugin(name: "Skyrim.esm", objectID: 0x14)

    private static func hit(links: [SpellHitEffectLinks]) -> SpellHitEvent {
        let payload = SpellPayload(
            spell: .plugin(name: "Skyrim.esm", objectID: 0x12FCD), sourcePlugin: "Skyrim.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: nil, name: "Flames"
        )
        return SpellHitEvent(
            hit: SpellHit(payload: payload, targets: [SpellHitTarget(key: target)]), links: links
        )
    }

    /// Without its own answer, an actor's centre is its effect transform's position.
    @Test func theCentreDefaultsToTheEffectTransform() {
        #expect(PointWorld().effectCentre(of: .player) == SIMD3(1, 2, 3))
    }

    /// A world that cannot aim leaves a beam on the direction it was launched in.
    @Test func aWorldWithoutAimsLeavesABeamAsLaunched() {
        let effects = EffectsCoordinator(world: PointWorld())
        effects.showBeam(LightningBeamTests.beam())
        effects.ageBeams(0.1)
        #expect(effects.beams.first?.direction == SIMD3(0, 1, 0))
    }

    /// A world without a posed skeleton gives particles no bones to spawn on.
    @Test func aWorldWithoutSkeletonsHasNoBoneSegments() {
        #expect(PointWorld().effectBoneSegments(of: Self.target) == nil)
    }

    @Test func playerSettingsTurnEachEffectOnOrOff() {
        let store = PlayerSettingsStore(persistence: nil)
        let effects = EffectsCoordinator()
        store.set(.impactEffects, to: 0)
        store.set(.decals, to: 1)
        store.set(.skinDecals, to: 0)
        store.set(.decalLimit, to: 40)
        store.set(.decalsPerFrame, to: .infinity)
        store.set(.gore, to: 0)
        effects.applyGraphicsSettings(store)
        #expect(!effects.goreEnabled)
        #expect(!effects.impactModelsEnabled)
        #expect(effects.decalsEnabled)
        #expect(!effects.skinDecalsEnabled)
        #expect(effects.decalLimit == 40)
        // A value that is not a finite count falls back to the game's cap.
        #expect(effects.decals.perFrameLimit == DecalRuntime.defaultPerFrameLimit)
    }

    @Test func bloodSettingsReadTheGameSettingsAndKeepTheRest() throws {
        let file = try GameSettingFixture.plugin(settings: [
            "fBloodSplatterDuration": .float(12), "iBloodSplatterMaxCount": .integer(9)
        ])
        let settings = BloodEffectSettings.resolve(
            store: GameSettingStore(plugins: [("Blood.esp", file)])
        )
        #expect(settings.duration == 12)
        #expect(settings.maxCount == 9)
        #expect(settings.flareSize == BloodEffectSettings.vanilla.flareSize)
        #expect(BloodEffectSettings.resolve(store: GameSettingStore(plugins: [])) == .vanilla)
    }

    /// A reset forgets the last health share, so the same share starts the heartbeat again.
    @Test func resetHealthCuesStartsTheHeartbeatAgain() {
        let effects = EffectsCoordinator()
        var imageSpace = ImageSpaceState()
        func step() -> HeartbeatChange? {
            effects.stepHealthCues(
                share: 0.15, seconds: 0.1, heartbeatPlaying: true, imageSpace: &imageSpace
            )
        }
        #expect(step() == .start(.slow))
        #expect(step() == nil)
        effects.resetHealthCues()
        #expect(step() == .start(.slow))
    }

    @Test func healthCuesWaitWhileTheWorldIsPaused() {
        let effects = EffectsCoordinator()
        var imageSpace = ImageSpaceState()
        let paused = effects.stepHealthCues(
            share: 0.1, seconds: 0, heartbeatPlaying: false, imageSpace: &imageSpace
        )
        #expect(paused == nil)
        _ = effects.stepHealthCues(
            share: 0.1, seconds: 0.5, heartbeatPlaying: false, imageSpace: &imageSpace
        )
        #expect(effects.heartbeatSound(.slow) == nil)
        #expect(effects.heartbeatSound(.fast) == nil)
    }

    @Test func anchorsPlaceTheirModel() {
        let world = PointWorld()
        let point = EffectsCoordinator.locate(.point(SIMD3(4, 5, 6)), world: world)
        #expect(point?.columns.3 == SIMD4(4, 5, 6, 1))
        let actor = EffectsCoordinator.locate(.actor(.player), world: world)
        #expect(actor?.columns.3 == SIMD4(1, 2, 3, 1))
        #expect(EffectsCoordinator.locate(.actor(.player), world: nil) == nil)
        #expect(EffectsCoordinator
            .locate(.node(.player, "NPC L MagicNode [LMag]"), world: nil) == nil)
        let surface = EffectsCoordinator.locate(.surface(.zero, normal: SIMD3(0, 0, 1)), world: nil)
        #expect(surface?.columns.3 == SIMD4(0, 0, 0, 1))
        let facing = EffectsCoordinator.locate(.facing(.one, forward: SIMD3(0, 1, 0)), world: nil)
        #expect(facing?.columns.3 == SIMD4(1, 1, 1, 1))
        let weapon = EffectsCoordinator.locate(.weapon(.player), world: world)
        #expect(weapon?.columns.3 == SIMD4(1, 2, 3, 1), "with no weapon bone, the actor")
    }

    @Test func aWeaponMembraneCoversOnlyTheHeldWeapon() {
        let world = PointWorld()
        #expect(EffectsCoordinator
            .membraneTarget(of: .weapon(.player), world: world) ==
            .playerHandWeapon(offHand: false))
        #expect(EffectsCoordinator
            .membraneTarget(of: .weapon(.player, hold: .offHand), world: world)
            == .playerHandWeapon(offHand: true))
        #expect(EffectsCoordinator
            .membraneTarget(of: .weapon(.player, hold: .bow), world: world)
            == .playerHandWeapon(offHand: true))
        #expect(EffectsCoordinator.membraneTarget(of: .weapon(Self.target), world: world) == nil)
        #expect(EffectsCoordinator.membraneTarget(of: .actor(Self.target), world: world) == nil)
        #expect(EffectsCoordinator.membraneTarget(of: .point(.zero), world: world) == nil)
    }

    @Test func aWorldByDefaultHasNoActiveEffect() {
        #expect(!PointWorld().hasActiveEffect(Self.target, on: .player))
    }

    @Test func aWorldByDefaultReplacesMembranes() {
        #expect(!PointWorld().stacksMembranes(on: Self.target))
    }

    @Test func goreOffStartsNoGoryHitEffect() {
        let effects = EffectsCoordinator(world: PointWorld())
        effects.goreEnabled = false
        var link = SpellHitEffectLinks(plugin: "Skyrim.esm", hitShader: FormID(0x51))
        link.isGory = true
        effects.handleSpellHit(Self.hit(links: [link]))
        #expect(effects.visualEffects.instances.isEmpty)
    }

    @Test func recordsThatNameNothingDrawNothing() {
        let effects = EffectsCoordinator()
        var imageSpace = ImageSpaceState()
        let key = ReferenceKey.plugin(name: "Skyrim.esm", objectID: 0x99)
        #expect(effects.detach(key, from: .actor(.player)) == 0)
        #expect(!effects.showCastingArt(
            FormID(0x99),
            fromPlugin: "Skyrim.esm",
            on: .node(.player, SpellHand.left.magicNode),
            shown: true
        ))
        #expect(!effects.showCastingArt(
            FormID(0x99),
            fromPlugin: "Skyrim.esm",
            on: .node(.player, SpellHand.left.magicNode),
            shown: false
        ))
        #expect(!effects.startModifier(key, strength: 1, on: &imageSpace))
        #expect(!effects.startTargetedModifier(
            key, strength: 1, target: ModifierTarget(point: .zero), on: &imageSpace
        ))
        effects.stopModifier(key, on: &imageSpace)
        effects.attachLasting(
            [SpellHitEffectLinks(plugin: "Skyrim.esm", hitShader: FormID(0x99))],
            to: .player
        )
        #expect(effects.visualEffects.models(camera: nil) { _ in nil }.isEmpty)
    }

    @Test func aSpellHitCountsItsTargetsAndEffects() {
        let world = PointWorld()
        let effects = EffectsCoordinator(world: world)
        let links = [
            SpellHitEffectLinks(
                plugin: "Skyrim.esm", imageSpaceModifier: FormID(0x50), hitShader: FormID(0x51),
                explosion: FormID(0x52), area: 10
            )
        ]
        effects.handleSpellHit(Self.hit(links: links))
        #expect(effects.spellHitCount == 1)
        #expect(effects
            .lastSpellHit == "Flames: 1 target(s), 0 effect(s)")
        effects.detonateAreaExplosions(of: Self.hit(links: links))
        #expect(world.detonations.isEmpty)
    }

    /// A projectile sets its own explosion off, so its hit adds none.
    @Test func onlyAHitWithoutAProjectileSetsTheMainEffectsExplosionOff() throws {
        let world = PointWorld()
        let effects = try EffectsCoordinator(
            records: EffectRecordStore(plugins: [
                ("skyrim.esm", ESMFixture.plugin(records: []))
            ]),
            world: world
        )
        var link = SpellHitEffectLinks(plugin: "Skyrim.esm", explosion: FormID(0x52), area: 10)
        link.isMain = true
        var payload = Self.hit(links: []).hit.payload
        payload.hand = .left
        func hit() -> SpellHitEvent {
            SpellHitEvent(
                hit: SpellHit(payload: payload, targets: [SpellHitTarget(key: Self.target)]),
                links: [link]
            )
        }
        effects.detonateAreaExplosions(of: hit())
        let blast = try #require(world.blasts.first)
        #expect(blast.actor == Self.target)
        #expect(blast.radius == 220)
        #expect(!blast.isHostile)
        #expect(blast.hand == .left)
        payload.isFromProjectile = true
        effects.detonateAreaExplosions(of: hit())
        #expect(world.blasts.count == 1)
    }

    @Test func thePoserIsHandedToTheModelDrawing() {
        let effects = EffectsCoordinator()
        let poser = StillEffectPoser()
        effects.posing = poser
        #expect(effects.posing === poser)
        #expect(effects.drawing.posing === poser)
        #expect(effects.explosionModelState("fx/blast.nif") == .loading)
        #expect(EffectsCoordinator().explosionModelState("fx/blast.nif") == .failed)
        effects.skip(2, onEffect: 1)
        #expect(!effects.hasSent("EndAnim", fromEffect: 1))
        #expect(!EffectsCoordinator().hasSent("EndAnim", fromEffect: 1))
    }

    @Test func aLastingLookOfARaceGoesAndTheOthersStay() throws {
        let effects = EffectsCoordinator()
        let glow = VisualEffectSpec(name: "Glow", artModel: "fx/glow.nif", membrane: nil)
        effects.visualEffects.attach(glow, to: .actor(Self.target), cause: .race, duration: nil)
        let smoke = VisualEffectSpec(name: "Smoke", artModel: "fx/smoke.nif", membrane: nil)
        let attached = effects.visualEffects.attach(
            smoke, to: .actor(Self.target), cause: .script, duration: nil
        )
        let script = try #require(attached)
        effects.detachLasting(from: Self.target)
        #expect(effects.visualEffects.instances.map(\.id) == [script])
        effects.endEffect(script)
        #expect(effects.visualEffects.instances.isEmpty)
    }

    /// Without meshes there is nothing to load ahead, and no art has a light node.
    @Test func effectsWithoutMeshesHaveNoArtLight() {
        let world = PointWorld()
        let effects = EffectsCoordinator(world: world)
        let spell = ReferenceKey.plugin(name: "Skyrim.esm", objectID: 0x12FCD)
        effects.preloadModels(["fx/glow.nif"], for: spell)
        effects.releaseModels(for: spell)
        #expect(effects.lightNode(ofModel: "fx/glow.nif", effect: 1) == nil)
        effects.visualEffects.attach(
            VisualEffectSpec(name: "Glow", artModel: "fx/glow.nif", membrane: nil),
            to: .actor(Self.target), cause: .spellHit, duration: nil, magicEffect: spell
        )
        #expect(effects.artLight(of: spell, on: Self.target) == nil)
    }

    @Test func anEffectWithoutDrawnParticlesHasNoParticleRead() {
        #expect(EffectsCoordinator().particles(ofEffect: 1) == nil)
    }
}

/// A poser that moves nothing.
private final class StillEffectPoser: EffectModelPosing {
    func pose(_: [VisualEffectModel], deltaTime _: Float) -> [Int: PosedEffectModel] {
        [:]
    }

    func playedSequences(ofEffect _: Int) -> [PlayedSequence] {
        []
    }

    func graphStatus(ofEffect _: Int, model _: String) -> EffectGraphStatus {
        .noGraph
    }

    func raise(_: String, onEffect _: Int) -> Bool {
        false
    }

    func explosionModelState(_: String) -> ExplosionModelState {
        .loading
    }
}
