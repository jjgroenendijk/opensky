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
    func detonateEffectExplosion(_ explosion: ReferenceKey, at position: SIMD3<Float>)
    /// Sets `explosion` off on `actor`, raised by its vertical offset, for `caster`.
    func detonateEffectExplosion(
        _ explosion: ReferenceKey, onActor actor: ReferenceKey, from caster: ReferenceKey
    )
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

    public func effectBoneSegments(of _: ReferenceKey) -> ParticleBoneSegments? {
        nil
    }

    /// Without actor heights the blast goes off at the actor's feet.
    public func detonateEffectExplosion(
        _ explosion: ReferenceKey, onActor actor: ReferenceKey, from _: ReferenceKey
    ) {
        guard let transform = effectTransform(of: actor) else { return }
        let feet = transform.columns.3
        detonateEffectExplosion(explosion, at: SIMD3(feet.x, feet.y, feet.z))
    }
}

public final class EffectsCoordinator {
    public static let instantArtDuration = EffectArtTiming.instantSeconds
    /// `fMagicAbsorbVisualTimer`: seconds an instant Absorb hit keeps its visual.
    public var absorbVisualSeconds: Float = 2.5

    public weak let world: (any EffectsWorld)?
    public let records: EffectRecordStore
    public internal(set) var visualEffects = VisualEffectRuntime()
    public private(set) var spellHitCount = 0
    public private(set) var lastSpellHit = "No spell hit yet."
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
        drawing = EffectModelDrawing(meshes: meshes)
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

    func removeAll(cause: VisualEffectCause? = nil) {
        visualEffects.removeAll(cause: cause)
    }

    public func detachAll(from actor: ReferenceKey) {
        visualEffects.detachAll(from: .actor(actor))
    }

    /// Shows a bare model, such as an explosion's `MODL`, at a point for a while.
    public func showModel(
        _ path: String,
        at anchor: EffectAnchor,
        cause: VisualEffectCause,
        duration: Float = EffectArtTiming.instantSeconds
    ) {
        let spec = VisualEffectSpec(name: path, artModel: path, membrane: nil)
        visualEffects.attach(spec, to: anchor, cause: cause, duration: duration)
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
            key, on: &imageSpace, strength: strength, fade: (false, 0), target: target
        )
    }

    /// Starts one `IMAD` on `imageSpace`. False when the key names none.
    @discardableResult
    public func startModifier(
        _ key: ReferenceKey,
        strength: Float,
        looping: Bool = false,
        fadeIn: Float = 0,
        on imageSpace: inout ImageSpaceState
    ) -> Bool {
        records.startModifier(
            key, on: &imageSpace, strength: strength, fade: (looping, fadeIn)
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

    /// One landed spell: the modifier when the player was hit, and the hit shader and art
    /// on each target. `detonateAreaExplosions(of:)` runs after, because an explosion
    /// starts its own modifier on the same image-space state.
    public func handleSpellHit(_ event: SpellHitEvent, imageSpace: inout ImageSpaceState) {
        spellHitCount += 1
        let targets = event.hit.targets.map(\.key)
        var started = 0
        var attached = 0
        for link in event.links {
            if
                targets.contains(.player),
                let modifier = records.resolve(link.imageSpaceModifier, fromPlugin: link.plugin),
                startModifier(modifier, strength: 1, on: &imageSpace)
            {
                started += 1
            }
            attached += attachHitEffects(link, to: targets, caster: event.hit.payload.caster)
        }
        lastSpellHit = "\(event.hit.payload.name): \(targets.count) target(s), "
            + "\(attached) effect(s), \(started) image-space modifier(s)"
    }

    /// The lasting look of an actor's race abilities: hit shaders and art that stay.
    public func attachLasting(_ links: [SpellHitEffectLinks], to actor: ReferenceKey) {
        for link in links {
            for (effect, plugin) in link.hitEffects {
                guard let key = records.resolve(effect, fromPlugin: plugin) else { continue }
                attach(key, to: .actor(actor), cause: .race, duration: nil)
            }
        }
    }

    /// Ages the effects and hands the renderer this frame's models and membranes.
    /// `extraModels` are the debris and hazard models other runtimes own.
    public func step(
        _ seconds: Float,
        extraModels: [VisualEffectModel],
        renderer: Renderer
    ) throws {
        visualEffects.advance(seconds)
        visualEffects.aim { [world] in world?.effectCentre(of: $0) }
        ageFlashLights(seconds)
        ageBeams(seconds)
        stepDecals(seconds)
        stepBlood(seconds, renderer: renderer)
        let world = world
        let effectModels = visualEffects.models(camera: world?.effectCamera) { anchor in
            Self.locate(anchor, world: world)
        }
        try drawing.draw((effectModels, extraModels), seconds: seconds, renderer: renderer)
        drawing.feedArrays(effectModels) { Self.arrayTargets(of: $0, walk: $1, world: world) }
        try syncDecals(renderer: renderer)
        try MembraneUpload(owner: self).set(renderer: renderer)
        ShaderParticleUpload(owner: self).step(seconds, renderer: renderer)
        renderer.setBloodyWeapons(weaponBlood.strengths)
    }

    private func attachHitEffects(
        _ link: SpellHitEffectLinks, to targets: [ReferenceKey], caster: ReferenceKey
    ) -> Int {
        guard goreEnabled || !link.isGory else { return 0 }
        var attached = 0
        for (slot, (effect, plugin)) in link.hitEffects.enumerated() {
            let facing = slot == SpellHitEffectLinks.artSlot && link.artFacesCaster ? caster : nil
            guard
                let key = records.resolve(effect, fromPlugin: plugin),
                let spec = records.visualEffectSpec(key)
            else { continue }
            let instant = link.isAbsorb && absorbVisualSeconds > 0
                ? absorbVisualSeconds
                : spec.membrane?.hitDuration ?? Self.instantArtDuration
            let duration = link.lastingSeconds ?? instant
            for target in targets
                where visualEffects.attach(
                    spec,
                    to: .actor(target),
                    cause: .spellHit,
                    duration: duration,
                    facing: facing,
                    replacesMembrane: world?.stacksMembranes(on: target) != true
                )
                != nil
            {
                attached += 1
            }
        }
        return attached
    }

    /// The main effect's explosion at the struck actor. One impact sets off one explosion;
    /// the other effects still reach the targets, each by its own conditions.
    public func detonateAreaExplosions(of event: SpellHitEvent) {
        for link in event.links where link.isMain {
            detonateAreaExplosion(link, hit: event.hit)
        }
    }

    private func detonateAreaExplosion(_ link: SpellHitEffectLinks, hit: SpellHit) {
        guard
            link.area > 0,
            let explosion = records.resolve(link.explosion, fromPlugin: link.plugin),
            let struck = hit.targets.first(where: \.isDirect) ?? hit.targets.first
        else { return }
        world?.detonateEffectExplosion(explosion, onActor: struck.key, from: hit.payload.caster)
    }

    /// An actor's membrane covers its body; a weapon's only the unskinned meshes it holds.
    static func membraneTarget(
        of anchor: EffectAnchor, world: (any EffectsWorld)?
    ) -> MembraneTarget? {
        switch anchor {
        case let .actor(key): return world?.membraneTarget(of: key)
        case let .weapon(key):
            if key == .player {
                return .playerWeapon
            }
            guard case let .actor(owner) = world?.membraneTarget(of: key) else { return nil }
            return .actorWeapon(owner)
        default: return nil
        }
    }

    static func locate(_ anchor: EffectAnchor, world: (any EffectsWorld)?) -> float4x4? {
        switch anchor {
        case let .actor(key): world?.effectTransform(of: key)
        case let .weapon(key): world?.effectBones(of: key)[EffectAnchor.weaponNode] ?? world?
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
    public func resetHealthCues() {
        healthCues.reset()
    }
}
