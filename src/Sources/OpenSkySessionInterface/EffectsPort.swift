public import OpenSkyAudio
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyWorldInterface
public import simd

/// What the world adapters use of `EffectsCoordinator`.
public protocol EffectsPort: AnyObject {
    func resetHealthCues()
    associatedtype PlayerHealthCues: PlayerHealthCuesPort
    func applyGraphicsSettings(_ store: PlayerSettingsStore)
    @discardableResult func attach(
        _ key: ReferenceKey,
        to anchor: EffectAnchor,
        cause: VisualEffectCause,
        placement: (duration: Float?, facing: ReferenceKey?)
    ) -> Int?
    func bloodyWeapon(of holder: ReferenceKey)
    func clearTemporaryBlood()
    var healthCues: PlayerHealthCues { get set }
    func heartbeatSound(_ heartbeat: Heartbeat) -> FormID?
    var records: EffectRecordStore { get }
    /// The gore switch is off, so no hit shows blood.
    var hidesGore: Bool { get }
    func showImpact(
        _ impact: Impact,
        decal: ImpactDecal?,
        at position: SIMD3<Float>,
        on surface: ImpactSurface
    )
    @discardableResult func placeImpactDecal(
        _ decal: ImpactDecal, at position: SIMD3<Float>, normal: SIMD3<Float>
    ) -> Bool
    /// Whether the mark a projectile leaves at `position` is near enough to the camera to show.
    func showsProjectileMark(at position: SIMD3<Float>, limitDivisor: Float) -> Bool
    /// From the camera to `position`; nil without a camera.
    func cameraDistance(to position: SIMD3<Float>) -> Float?
    var skinDecals: SkinDecalRuntime { get }
    /// The decals placed in the world, such as blood on the ground.
    var decals: DecalRuntime { get }
    @discardableResult func splatterScreen(damage: Float) -> Int
    @discardableResult func splatterScreen(count: Int) -> Int
    @discardableResult func startModifier(
        _ key: ReferenceKey,
        strength: Float,
        fade: (looping: Bool, fadeIn: Float),
        on imageSpace: inout ImageSpaceState
    ) -> Bool
    /// Starts a one-shot `IMAD` whose use-target blur centres on `target`.
    @discardableResult func startTargetedModifier(
        _ key: ReferenceKey,
        strength: Float,
        target: ModifierTarget?,
        on imageSpace: inout ImageSpaceState
    ) -> Bool
    func stepHealthCues(
        share: Float,
        seconds: Float,
        heartbeatPlaying: Bool,
        imageSpace: inout ImageSpaceState
    ) -> HeartbeatChange?
    var visualEffects: VisualEffectRuntime { get }
    /// Where effect `id` stands, and the live particles of each of its particle systems.
    func particles(ofEffect id: Int) -> (origin: SIMD3<Float>, live: [(String, Int)])?
    @discardableResult func detach(_ key: ReferenceKey, from anchor: EffectAnchor) -> Int
    @discardableResult func showWeatherEffect(_ effect: FormID, shown: Bool) -> Bool
    func removeWeatherEffects()
    @discardableResult func showCastingArt(
        _ art: FormID,
        fromPlugin plugin: String,
        on anchor: EffectAnchor,
        shown: Bool
    ) -> Bool

    var flashLights: [FlashLight] { get }
    var beams: [LightningBeam] { get }

    func showBeam(_ beam: LightningBeam)
    /// The flames that live now.
    var flames: [LiveFlame] { get }
    /// Replaces the shown flames.
    func showFlames(_ flames: [LiveFlame])
    /// The hazards that show now, those that play their end too.
    var hazards: [LiveHazard] { get }
    /// Shows `hazards` and lets those that are gone play their end.
    func showHazards(_ hazards: [ShownHazard], seconds: Float) -> HazardLookChanges
    /// The widest declination variation of a model's particle emitters; nil without one.
    func widestDeclinationVariation(ofModel path: String) -> Float?

    func addFlashLight(_ flash: FlashLight)
    /// How far the load of an explosion's model is, with its times. The first call starts it.
    func explosionModelState(_ path: String) -> ExplosionModelState
    func attachLasting(_ links: [SpellHitEffectLinks], to actor: ReferenceKey)
    /// Ends the looks of `attachLasting`.
    func detachLasting(from actor: ReferenceKey)
    func detachAll(from actor: ReferenceKey)
    /// Whether the graph of effect `id` has sent `event` since it started.
    func hasSent(_ event: String, fromEffect id: Int) -> Bool
    /// Moves the graph of effect `id` on by `seconds` once it runs.
    func skip(_ seconds: Float, onEffect id: Int)
    func endEffect(_ id: Int)
    /// Where the light of the art that a magic effect shows on `actor` hangs. Nil for an
    /// effect with no art, or whose art has not loaded.
    func artLight(of magicEffect: ReferenceKey, on actor: ReferenceKey) -> SIMD3<Float>?
    /// Loads the models of `spell` in the background, and counts the request.
    func preloadModels(_ paths: [String], for spell: ReferenceKey)
    /// Takes one request back; the last one lets go of loads that still run.
    func releaseModels(for spell: ReferenceKey)
    /// The centre of a loaded effect model's bounds, in its own space.
    func modelCentre(of path: String) -> SIMD3<Float>?
    /// Where the light model at `path` hangs and shines; nil when it does not load.
    func lightNodes(ofModel path: String) -> LightModelNodes?
    /// Where the light node of effect `id` is now, in the space of its model at `path`.
    func lightNode(ofModel path: String, effect id: Int) -> float4x4?
    func detonateAreaExplosions(of event: SpellHitEvent)
    func handleSpellHit(_ event: SpellHitEvent)
    func showModel(
        _ path: String,
        at anchor: EffectAnchor,
        cause: VisualEffectCause,
        look: (duration: Float, scale: Float)
    )
    func showMuzzleFlash(
        _ flash: MuzzleFlash,
        at position: SIMD3<Float>,
        along direction: SIMD3<Float>
    )
    func step(_ seconds: Float, extraModels: [VisualEffectModel], renderer: Renderer) throws
    func stopModifier(_ key: ReferenceKey, fadeOut: Float, on imageSpace: inout ImageSpaceState)
}

/// The default arguments a protocol requirement cannot carry.
extension EffectsPort {
    @discardableResult public func attach(
        _ key: ReferenceKey,
        to anchor: EffectAnchor,
        cause: VisualEffectCause,
        duration: Float?,
        facing: ReferenceKey? = nil
    ) -> Int? {
        attach(key, to: anchor, cause: cause, placement: (duration, facing))
    }

    public func showModel(_ path: String, at anchor: EffectAnchor, cause: VisualEffectCause) {
        showModel(path, at: anchor, cause: cause, duration: EffectArtTiming.instantSeconds)
    }

    public func showModel(
        _ path: String, at anchor: EffectAnchor, cause: VisualEffectCause, duration: Float
    ) {
        showModel(path, at: anchor, cause: cause, look: (duration, 1))
    }

    @discardableResult public func startModifier(
        _ key: ReferenceKey,
        strength: Float,
        looping: Bool = false,
        fadeIn: Float = 0,
        on imageSpace: inout ImageSpaceState
    ) -> Bool {
        startModifier(key, strength: strength, fade: (looping, fadeIn), on: &imageSpace)
    }
}
