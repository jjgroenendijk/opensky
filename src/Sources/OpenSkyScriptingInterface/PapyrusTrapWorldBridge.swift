import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldState
import simd

/// What the trap natives reach in the running game. The app answers it.
public protocol PapyrusTrapWorldBridge: AnyObject {
    /// Places `count` copies of the base form `base` at `anchor`. Returns the last
    /// placed reference, or nil when the base cannot be placed here.
    func placeAtMe(_ base: ReferenceKey, at anchor: ReferenceKey, count: Int) -> ReferenceKey?
    /// Lays `base` on the ground under `actor`, turned to fit it, with a body that never
    /// moves. Nil when it cannot be placed here.
    func attachAshPile(_ base: ReferenceKey, to actor: ReferenceKey) -> ReferenceKey?
    /// Pushes a simulated body. False when `reference` has no dynamic body.
    func applyImpulse(_ impulse: SIMD3<Float>, to reference: ReferenceKey) -> Bool
    /// Knocks an actor back at `speed` units per second, along `direction` or, when
    /// it is nil, away from `source`. A negative speed pulls. False when the actor
    /// cannot be pushed.
    func pushActor(
        _ actor: ReferenceKey, awayFrom source: ReferenceKey,
        along direction: SIMD3<Float>?, speed: Float
    ) -> Bool
    /// Knocks an actor down as a ragdoll, away from `source` at `magnitude` Havok metres a
    /// second; a negative magnitude pulls. False when nothing knocked it.
    func knockDownActor(_ actor: ReferenceKey, awayFrom source: ReferenceKey, magnitude: Float)
        -> Bool
    /// Staggers an actor by `magnitude`, 0 to 1. False when it cannot stagger.
    func staggerActor(_ actor: ReferenceKey, magnitude: Float) -> Bool
    /// True for the player and for an actor whose AI runs at the High process level.
    func isAtFullAIDetail(_ actor: ReferenceKey) -> Bool
    /// True for an actor no area stagger starts on, such as one that staggers already
    /// (docs/skyrim/scripting/papyrus-session-natives.md).
    func refusesAreaStagger(_ actor: ReferenceKey) -> Bool
    /// `strength` after the actor's "Mod Incoming Stagger" perk entry points.
    func incomingStagger(_ strength: Float, on actor: ReferenceKey) -> Float
    /// A trap hit `victim` for `damage` while its cause, set by `SetActorCause`, was
    /// `cause`: the hit counts as an attack by that actor.
    func noteTrapHit(on victim: ReferenceKey, by cause: ReferenceKey, damage: Float)
    /// A trap hit `victim`: its death from this hit has no killer, whoever struck it before
    /// (docs/skyrim/physics/traps.md#the-cause-of-a-trap).
    func noteStrikeWithoutKiller(on victim: ReferenceKey)
    /// Sets whether a reference's collision simulates. False when it has no cell.
    func setMotionType(_ motionType: ReferenceMotionType, of reference: ReferenceKey) -> Bool
    /// Puts an object back where its plugin placed it, or at the position of `target` with
    /// its own rotation. False for an actor, which the script bridge resets.
    func resetReference(_ reference: ReferenceKey, to target: ReferenceKey?) -> Bool
    /// Gives a container the contents of its record again. Any other object keeps its own.
    func resetContents(of entry: RuntimeReferenceEntry)
    /// A sound of `owner` at `position`, for detection. `level` is 0 to 100 or more.
    func createDetectionEvent(owner: ReferenceKey, level: Float, at position: SIMD3<Float>)
    /// Fires `weapon` with `ammunition` from `source`, along its facing. False when
    /// nothing flies.
    func fireWeapon(
        _ weapon: ReferenceKey, from source: ReferenceKey, ammunition: ReferenceKey?
    ) -> Bool
}
