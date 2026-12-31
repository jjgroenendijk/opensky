// The shell of visual effects: turns spell hits and race abilities into
// attached effects, starts image-space modifiers, and hands the renderer this
// frame's effect models and membranes. The rules sit in `VisualEffectRuntime`
// and the record resolvers. See docs/opensky/rendering/visual-effects.md.

import Foundation
public import OpenSkyAudio
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyWorldInterface
public import simd

/// What the effects need from the session around them.
@MainActor
public protocol EffectsWorld: AnyObject {
    /// An actor's feet, facing its heading; nil when it is not resident.
    func effectTransform(of actor: ReferenceKey) -> float4x4?
    /// An actor's feet plus half its height, its feet when dead; an object's position.
    func effectCentre(of reference: ReferenceKey) -> SIMD3<Float>?
    /// The actor's posed bones in world space by name; empty when it has no pose.
    func effectBones(of actor: ReferenceKey) -> [String: float4x4]
    /// The unit direction `caster` aims its spells in; nil when it aims nowhere, such as
    /// an object that casts.
    func beamAim(of caster: ReferenceKey) -> SIMD3<Float>?
    /// The actor's bone segments in world space, where effect shader particles are born.
    func effectBoneSegments(of actor: ReferenceKey) -> ParticleBoneSegments?
    /// The view, for effects that ride the camera; nil before a renderer exists.
    var effectCamera: VisualEffectRuntime.CameraPose? { get }
    /// The meshes a membrane on `actor` covers; nil when none are drawn.
    func membraneTarget(of actor: ReferenceKey) -> MembraneTarget?
    /// The actor's race has `DATA` flag `0x20000000`: a new membrane runs beside a
    /// matching one instead of replacing it.
    func stacksMembranes(on actor: ReferenceKey) -> Bool
    /// `magicEffect`, an `MGEF`, acts on `actor` now.
    func hasActiveEffect(_ magicEffect: ReferenceKey, on actor: ReferenceKey) -> Bool
    func detonateEffectExplosion(_ explosion: ReferenceKey, at position: SIMD3<Float>)
    /// Sets an effect's explosion off on its actor, raised by its vertical offset.
    func detonateEffectExplosion(_ blast: EffectExplosion)
}

extension EffectsWorld {
    public func effectCentre(of reference: ReferenceKey) -> SIMD3<Float>? {
        effectTransform(of: reference).map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) }
    }

    public func effectBones(of _: ReferenceKey) -> [String: float4x4] {
        [:]
    }

    public func stacksMembranes(on _: ReferenceKey) -> Bool {
        false
    }

    public func hasActiveEffect(_: ReferenceKey, on _: ReferenceKey) -> Bool {
        false
    }

    public func effectBoneSegments(of _: ReferenceKey) -> ParticleBoneSegments? {
        nil
    }

    /// Without actor heights the blast goes off at the actor's feet.
    public func detonateEffectExplosion(_ blast: EffectExplosion) {
        guard let transform = effectTransform(of: blast.actor) else { return }
        let feet = transform.columns.3
        detonateEffectExplosion(blast.explosion, at: SIMD3(feet.x, feet.y, feet.z))
    }
}

public final class EffectsCoordinator {
    public static let instantArtDuration = EffectArtTiming.instantSeconds
    /// `fMagicAbsorbVisualTimer`: seconds an instant Absorb hit keeps its visual.
    public var absorbVisualSeconds: Float = 2.5

    public weak let world: (any EffectsWorld)?
    public let records: EffectRecordStore
    public internal(set) var visualEffects = VisualEffectRuntime()
    /// The weather effects that play their end, by instance id.
    var weatherStops: [Int: EffectGraphStop] = [:]
    public internal(set) var spellHitCount = 0
    public internal(set) var lastSpellHit = "No spell hit yet."
    /// Model paths that failed to load, so a bad path is tried once.
    /// Marks impacts leave on surfaces.
    public internal(set) var decals = DecalRuntime()
    /// Marks on actors, which move with them.
    public internal(set) var skinDecals = SkinDecalRuntime()
    /// Impact models (dust, sparks, blood spray) show where a hit or step lands.
    public var impactModelsEnabled = true
    /// Off, an effect marked Gory Visuals starts no hit shader or art.
    public var goreEnabled = true
    public internal(set) var impactCount = 0
    /// The last impact shown, so the readout can show it again.
    public internal(set) var lastImpact: (impact: Impact, decal: ImpactDecal?)?
    var decalsChanged = false
    /// The particle systems of each live effect, by instance id.
    /// A library only the main thread uses; nil draws membranes only.
    public let meshes: MeshLibrary?
    /// Poses the effect models whose nodes move; nil draws every model as authored.
    public var posing: (any EffectModelPosing)? {
        get { drawing.posing }
        set { drawing.posing = newValue }
    }

    let drawing: EffectModelDrawing
    /// The spell art a script asked for early; nil without a library to load for.
    public let artPreloads: EffectArtPreloads?

    /// Blood that lasts: on the screen after the player is hit, and on weapons.
    public internal(set) var screenBlood = ScreenBloodRuntime()
    public internal(set) var weaponBlood = WeaponBloodRuntime()
    public let bloodSettings: BloodEffectSettings
    var screenBloodTextures: ScreenBloodTextures?
    var drewScreenBlood = false
    /// Short lights: muzzle flashes and blasts (EffectsCoordinator+Flashes.swift).
    public internal(set) var flashLights: [FlashLight] = []
    /// Beam projectiles shown at their casters' hands (EffectsCoordinator+Flashes.swift).
    public internal(set) var beams: [LightningBeam] = []
    var beamCount = 0
    /// The flames of held spells and breaths (EffectsCoordinator+Flashes.swift).
    public internal(set) var flames: [LiveFlame] = []
    /// The looks of the live hazards (EffectsCoordinator+Hazards.swift).
    var hazardLooks = HazardLooks()
    /// The heartbeat and pulse while the player's health is low.
    public var healthCues = PlayerHealthCues()
    /// The menu blur modifier runs.
    public private(set) var holdsMenuBlur = false

    /// Without records there is no game, and every effect draws nothing.
    public init(
        records: EffectRecordStore = .empty,
        meshes: MeshLibrary? = nil,
        blood: BloodEffectSettings = .vanilla,
        world: (any EffectsWorld)? = nil
    ) {
        self.records = records
        self.meshes = meshes
        artPreloads = meshes.map(EffectArtPreloads.init(meshes:))
        drawing = EffectModelDrawing(meshes: meshes, addOns: SharedAddOnModels(records: records))
        self.world = world
        bloodSettings = blood
        screenBlood.settings = blood
        weaponBlood.settings = blood
    }

    /// Attaches any `RFCT`, `EFSH`, or `ARTO` by key. Nil when it draws nothing.
    @discardableResult
    public func attach(
        _ key: ReferenceKey,
        to anchor: EffectAnchor,
        cause: VisualEffectCause,
        duration: Float?,
        facing: ReferenceKey? = nil
    ) -> Int? {
        guard let spec = records.visualEffectSpec(key) else { return nil }
        return visualEffects.attach(
            spec, to: anchor, cause: cause, duration: duration,
            facing: spec.facesTarget ? facing : nil
        )
    }

    /// Removes the `RFCT`, `EFSH`, or `ARTO` named by `key` from `anchor`. Returns how
    /// many instances went.
    @discardableResult
    public func detach(_ key: ReferenceKey, from anchor: EffectAnchor) -> Int {
        guard let spec = records.visualEffectSpec(key) else { return 0 }
        return visualEffects.detach(spec, from: anchor)
    }

    public func hasSent(_ event: String, fromEffect id: Int) -> Bool {
        posing?.hasSent(event, fromEffect: id) ?? false
    }

    public func skip(_ seconds: Float, onEffect id: Int) {
        posing?.skip(seconds, onEffect: id)
    }

    public func endEffect(_ id: Int) {
        visualEffects.end(id)
    }

    /// A hand's casting art, under the hand's magic node. Returns false when the art
    /// draws nothing. See docs/skyrim/magic/spellcasting.md#hand-art-and-casting-light.
    @discardableResult
    public func showCastingArt(
        _ art: FormID, fromPlugin plugin: String, on anchor: EffectAnchor, shown: Bool
    ) -> Bool {
        guard let key = records.resolve(art, fromPlugin: plugin) else { return false }
        guard shown else { return detach(key, from: anchor) > 0 }
        return attach(key, to: anchor, cause: .casting, duration: nil) != nil
    }

    public func particles(ofEffect id: Int) -> (origin: SIMD3<Float>, live: [(String, Int)])? {
        drawing.particles(ofEffect: id)
    }

    /// The models at most three effects show at once.
    public func limitShared(_ models: SharedModelLimit) {
        visualEffects.sharedModels = models
    }

    func removeAll(cause: VisualEffectCause? = nil) {
        visualEffects.removeAll(cause: cause)
    }

    public func detachLasting(from actor: ReferenceKey) {
        visualEffects.detachAll(from: .actor(actor), cause: .race)
    }

    public func detachAll(from actor: ReferenceKey) {
        visualEffects.detachAll(from: .actor(actor))
    }

    /// Shows a bare model, such as an explosion's `MODL`, at a point for a while.
    public func showModel(
        _ path: String,
        at anchor: EffectAnchor,
        cause: VisualEffectCause,
        look: (duration: Float, scale: Float)
    ) {
        var spec = VisualEffectSpec(name: path, artModel: path, membrane: nil)
        spec.scale = look.scale
        visualEffects.attach(spec, to: anchor, cause: cause, duration: look.duration)
    }

    /// Starts a one-shot `IMAD` whose use-target blur centres on `target`.
    @discardableResult
    public func startTargetedModifier(
        _ key: ReferenceKey,
        strength: Float,
        target: ModifierTarget?,
        on imageSpace: inout ImageSpaceState
    ) -> Bool {
        records.startModifier(
            key, on: &imageSpace, strength: strength, target: target
        )
    }

    /// Starts one more instance of an `IMAD` on `imageSpace`, as a script's `Apply` does.
    /// False when the key names none.
    @discardableResult
    public func startModifier(
        _ key: ReferenceKey,
        strength: Float,
        looping: Bool = false,
        fadeIn: Float = 0,
        on imageSpace: inout ImageSpaceState
    ) -> Bool {
        records.startModifier(
            key, on: &imageSpace, strength: strength, fade: (looping, fadeIn), stacks: true
        )
    }

    /// Stops every running instance of the `IMAD` `key` on `imageSpace`, over `fadeOut` s.
    public func stopModifier(
        _ key: ReferenceKey, fadeOut: Float = 0, on imageSpace: inout ImageSpaceState
    ) {
        imageSpace.stopModifier(key, fadeOut: fadeOut)
    }

    /// Starts the `IMID` modifier at strength 1 while `wanted`, and stops it when not.
    /// The menus share one instance, so a menu that opens over another starts nothing.
    public func setMenuBlur(_ wanted: Bool, on imageSpace: inout ImageSpaceState) {
        guard wanted != holdsMenuBlur, let key = records.menuModifier else { return }
        if wanted {
            holdsMenuBlur = startModifier(key, strength: 1, looping: true, on: &imageSpace)
        } else {
            stopModifier(key, on: &imageSpace)
            holdsMenuBlur = false
        }
    }

    /// Ages the effects and hands the renderer this frame's models and membranes.
    /// `extraModels` are the debris and projectile models other runtimes own.
    public func step(
        _ seconds: Float,
        extraModels: [VisualEffectModel],
        renderer: Renderer
    ) throws {
        artPreloads?.deliver(to: meshes)
        visualEffects.advance(seconds)
        stepWeatherStops(seconds)
        endFinishedLooks()
        visualEffects.aim { [world] in world?.effectCentre(of: $0) }
        ageFlashLights(seconds)
        ageBeams(seconds)
        stepDecals(seconds)
        stepBlood(seconds, renderer: renderer)
        let world = world
        let effectModels = visualEffects.models(camera: world?.effectCamera) { anchor in
            Self.locate(anchor, world: world)
        }
        try drawing.draw(
            (effectModels + flameModels + hazardModels, extraModels),
            seconds: seconds,
            renderer: renderer
        )
        drawing.feedArrays(effectModels) { Self.arrayTargets(of: $0, walk: $1, world: world) }
        try syncDecals(renderer: renderer)
        try MembraneUpload(owner: self).set(renderer: renderer)
        ShaderParticleUpload(owner: self).step(seconds, renderer: renderer)
        renderer.setBloodyWeapons(weaponBlood.strengths)
    }

    /// An actor's membrane covers its body; a weapon's only the unskinned meshes it holds.
    static func membraneTarget(
        of anchor: EffectAnchor, world: (any EffectsWorld)?
    ) -> MembraneTarget? {
        switch anchor {
        case let .actor(key): return world?.membraneTarget(of: key)
        case let .weapon(key, hold):
            let offHand = hold.node == WeaponHold.offHand.node
            if key == .player {
                return .playerHandWeapon(offHand: offHand)
            }
            guard case let .actor(owner) = world?.membraneTarget(of: key) else { return nil }
            return .actorHandWeapon(owner, offHand: offHand)
        default: return nil
        }
    }

    static func locate(_ anchor: EffectAnchor, world: (any EffectsWorld)?) -> float4x4? {
        switch anchor {
        case let .actor(key): world?.effectTransform(of: key)
        case let .weapon(key, hold): world?.effectBones(of: key)[hold.node] ?? world?
            .effectTransform(of: key)
        case let .node(key, node): world?.effectBones(of: key)[node] ?? world?
            .effectTransform(of: key)
        case let .point(position): translation(position)
        case let .surface(position, normal): surfaceTransform(position, normal: normal)
        case let .facing(position, forward): VisualEffectRuntime.facing(position, forward: forward)
        }
    }

    static func translation(_ position: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(position, 1)
        return matrix
    }
}

extension EffectsCoordinator {
    public func preloadModels(_ paths: [String], for spell: ReferenceKey) {
        artPreloads?.hold(paths, for: spell, in: meshes)
    }

    public func releaseModels(for spell: ReferenceKey) {
        artPreloads?.release(spell)
    }

    public func resetHealthCues() {
        healthCues.reset()
    }
}
