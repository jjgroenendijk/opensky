// The loose bodies and hanging actors that Telekinesis and Grab Actor hold.
// See docs/skyrim/physics/grab.md#magic-holds.

public import OpenSkyFormatsESM
import simd

@MainActor
public protocol MagicHeldBodyWorld {
    /// The loose body `ray` reaches within `reach`, first, then up to `limit` bodies in all
    /// that lie around it.
    func telekinesisTargets(
        along ray: MagicAimRay, within reach: Float, limit: Int
    ) -> [MagicHeldObject]
    /// A loose body, or the body that a held actor hangs from. Nil when it is gone.
    func heldBody(_ object: MagicHeldObject) -> MagicHeldBody?
    func pushBody(_ object: MagicHeldObject, impulse: SIMD3<Float>)
    /// The distance along `ray` to the first thing within `reach` that is not in `ignored`.
    func nearestHit(
        along ray: MagicAimRay, within reach: Float, ignoring ignored: [ReferenceKey]
    ) -> Float?
    /// The player holds an object with the hand.
    var playerHandHolds: Bool { get }
    func emptyPlayerHand()
    /// The load-order `SNDR` of a Telekinesis grab, or of a throw.
    func telekinesisSound(throwing: Bool) -> FormID?
    /// Marks a body the player threw, so it does not hurt the player.
    func markThrownByPlayer(_ key: ReferenceKey)
    /// Makes `actor` limp and hangs it from its chest.
    func hangActor(_ actor: ReferenceKey) -> MagicActorHang
    /// Moves the held body of a hanging `actor` at `velocity`.
    func steerHungActor(_ actor: ReferenceKey, velocity: SIMD3<Float>)
    /// Gives `actor` its weight back and throws it away from `caster`.
    func throwActor(_ actor: ReferenceKey, from caster: ReferenceKey, force: Float)
}
