// The values an explosion carries and the world seam it acts through. The
// runtime decides; the session applies damage, plays sounds, starts the
// image-space modifier, and places hazards. See docs/skyrim/formats/explosions.md.

public import OpenSkyCombatInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

/// Everything an explosion needs from the session around it.
@MainActor
public protocol ExplosionWorld: AnyObject {
    /// Actors a blast can reach, with their feet positions.
    func explosionTargets() -> [MeleeTarget]
    /// Where the camera is, which sets the image-space strength.
    func explosionViewer() -> SIMD3<Float>?
    /// The swap effect is then measured from the camera instead of the player.
    var isKillCamPlaying: Bool { get }
    /// `owner` made the explosion; it is the attacker when it is an actor.
    @discardableResult
    func applyExplosionDamage(
        _ amount: Float, to target: ReferenceKey, from owner: ReferenceKey?
    ) -> Bool
    /// Tells the scripts of what the blast reached. Nobody reacts to it.
    func queueExplosionHit(_ hit: ScriptHitEvent)
    /// The movable `object` that the blast hit takes over the blast's cause.
    func passExplosionCause(_ cause: ReferenceKey, to object: ReferenceKey)
    /// The cause a script set on the explosion itself.
    func causeSet(on explosion: ReferenceKey) -> ReferenceKey?
    func playExplosionSound(_ sound: ReferenceKey, at position: SIMD3<Float>)
    /// `target` is the blast's place and `model` the explosion's model there. A use-target
    /// radial blur centres on the model's bounds. Nil for the fixed swap modifier.
    func startExplosionImageSpace(
        _ modifier: ReferenceKey, strength: Float, target: SIMD3<Float>?, model: String?
    )
    /// Places a hazard. Returns false when the session cannot.
    /// `cause` becomes the hazard's owner when it is an actor.
    @discardableResult
    func placeExplosionHazard(
        _ hazard: ReferenceKey, at position: SIMD3<Float>, cause: ReferenceKey?
    ) -> Bool
    /// How far the load of the explosion's own model is. The first call starts it.
    func explosionModelState(_ path: String) -> ExplosionModelState
    /// Shows the explosion's own model at the blast for `seconds`.
    func showExplosionModel(_ path: String, at position: SIMD3<Float>, seconds: Float)
    /// Lights the blast with a `LIGH` that fades from full to dark over `seconds`.
    func showExplosionLight(_ light: ReferenceKey, at position: SIMD3<Float>, seconds: Float)
    /// Plays an `IPDS` on the surface under the blast.
    func playExplosionImpact(_ dataSet: ReferenceKey, at position: SIMD3<Float>)
    /// How far along the line from `start` to `end` the first wall is, or nil when clear.
    func explosionObstruction(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Float?
    /// The resident placed objects within `radius` of `center`, by their origin.
    func explosionObjects(within radius: Float, of center: SIMD3<Float>) -> [MeleeTarget]
    /// The resident placed objects a cone treats on its own whose collision overlaps
    /// `bounds`: spell targets and trigger volumes. Actors and loose bodies are left out.
    func coneObjects(overlapping bounds: ModelBounds) -> [ConeObject]
    /// True when any of `forms` has `keyword` in its own keywords.
    func formsHaveKeyword(_ forms: [ReferenceKey], keyword: ReferenceKey) -> Bool
    /// Deals `amount` destruction damage to `object`. False when it is not destructible.
    @discardableResult
    func applyDestructionDamage(
        _ amount: Float, to object: ReferenceKey, by attacker: ReferenceKey?
    ) -> Bool
    /// Puts the new reference in the world. False when it cannot.
    @discardableResult
    func placeExplosionObject(_ placement: ExplosionObjectPlacement) -> Bool
    /// `owner` made a detection sound event of the `EXPL` sound level at `position`.
    func noteExplosionSound(owner: ReferenceKey, level: UInt32?, at position: SIMD3<Float>)
    /// The blast hit `victim`, and its maker carried `cause`: the hit counts as an attack by
    /// that actor.
    func noteTrapHit(on victim: ReferenceKey, by cause: ReferenceKey, damage: Float)
    /// The cause a script set on `maker` when it is an object, such as a trap. The explosion
    /// of its projectile copies it (docs/skyrim/physics/traps.md#the-cause-of-a-trap).
    func objectCause(of maker: ReferenceKey) -> ReferenceKey?
    /// Casts the `EXPL` enchantment from `shooter` on `targets`; a hostile one skips the
    /// shooter. Returns the actors it reached.
    @discardableResult
    func castExplosionEnchantment(
        _ enchantment: ReferenceKey, from shooter: ReferenceKey?, on targets: [ReferenceKey]
    ) -> [ReferenceKey]
}

extension ExplosionWorld {
    public var isKillCamPlaying: Bool {
        false
    }

    public func noteTrapHit(on _: ReferenceKey, by _: ReferenceKey, damage _: Float) {}

    public func queueExplosionHit(_: ScriptHitEvent) {}

    public func passExplosionCause(_: ReferenceKey, to _: ReferenceKey) {}

    public func causeSet(on _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    public func objectCause(of _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    public func showExplosionLight(_: ReferenceKey, at _: SIMD3<Float>, seconds _: Float) {}
    public func playExplosionImpact(_: ReferenceKey, at _: SIMD3<Float>) {}

    public func explosionObstruction(from _: SIMD3<Float>, to _: SIMD3<Float>) -> Float? {
        nil
    }

    public func explosionObjects(within _: Float, of _: SIMD3<Float>) -> [MeleeTarget] {
        []
    }

    public func coneObjects(overlapping _: ModelBounds) -> [ConeObject] {
        []
    }

    public func formsHaveKeyword(_: [ReferenceKey], keyword _: ReferenceKey) -> Bool {
        false
    }

    public func applyDestructionDamage(
        _: Float, to _: ReferenceKey, by _: ReferenceKey?
    ) -> Bool {
        false
    }

    public func placeExplosionObject(_: ExplosionObjectPlacement) -> Bool {
        false
    }

    public func noteExplosionSound(owner _: ReferenceKey, level _: UInt32?, at _: SIMD3<Float>) {}

    public func castExplosionEnchantment(
        _: ReferenceKey, from _: ReferenceKey?, on _: [ReferenceKey]
    ) -> [ReferenceKey] {
        []
    }
}
