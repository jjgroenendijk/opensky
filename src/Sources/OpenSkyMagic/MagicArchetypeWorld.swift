// The part of the world the later archetypes reach: commanding, race changes, holding
// bodies and actors, and the Guide path. Every member has a default that does
// nothing, so a session without the seam leaves the effect counted and harmless.
// See docs/skyrim/magic/archetypes.md.

public import OpenSkyFormatsESM
public import OpenSkyMagicInterface
import simd

/// Where an actor looks from and toward.
nonisolated public struct MagicAimRay: Equatable, Sendable {
    public let origin: SIMD3<Float>
    public let direction: SIMD3<Float>

    public init(origin: SIMD3<Float>, direction: SIMD3<Float>) {
        self.origin = origin
        self.direction = direction
    }
}

/// A loose rigid body as Telekinesis steers it.
nonisolated public struct MagicHeldBody: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let velocity: SIMD3<Float>
    public let mass: Float
    /// The mass of the heaviest body that touches it.
    public let heaviestContact: Float?
    /// The player stands on it.
    public var carriesPlayer = false

    public init(
        position: SIMD3<Float>, velocity: SIMD3<Float>, mass: Float, heaviestContact: Float? = nil
    ) {
        self.position = position
        self.velocity = velocity
        self.mass = mass
        self.heaviestContact = heaviestContact
    }
}

/// How Grab Actor holds an actor (docs/skyrim/physics/grab.md#magic-holds).
nonisolated public enum MagicActorHang: Equatable, Sendable {
    /// It fell limp and hangs from its chest.
    case limp
    /// It cannot be knocked down, so it is held on its feet.
    case upright
    /// It has no body to hold.
    case refused
}

/// What a Guide trail follows, or why it has none.
nonisolated public enum MagicGuidePath: Equatable, Sendable {
    /// The caster has no quest target.
    case noMarker
    /// A target exists, but no path reaches it.
    case noPath
    /// World points from the caster toward the target, the caster first.
    case path([SIMD3<Float>])
}

@MainActor
public protocol MagicArchetypeWorld: AnyObject {
    /// `actor` takes `caster`'s side, as a summon does.
    func commandActor(_ actor: ReferenceKey, for caster: ReferenceKey)
    func putWeaponsAway(of key: ReferenceKey)
    /// Sets the eaten flag `HasBeenEaten` reads.
    func markEaten(_ key: ReferenceKey)
    /// Where `key` looks from and toward.
    func aimRay(of key: ReferenceKey) -> MagicAimRay?
    /// The loose body `caster`'s aim reaches within `reach`, first, then up to `limit` bodies
    /// in all that lie around it.
    func telekinesisTargets(
        for caster: ReferenceKey, within reach: Float, limit: Int
    ) -> [ReferenceKey]
    /// A loose body, or the body that a held actor hangs from. Nil when it is gone.
    func heldBody(_ key: ReferenceKey) -> MagicHeldBody?
    func pushBody(_ key: ReferenceKey, impulse: SIMD3<Float>)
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
    /// Makes `actor` limp and hangs it from its chest. False when it cannot be held.
    func hangActor(_ actor: ReferenceKey) -> MagicActorHang
    /// Moves the held body of a hanging `actor` at `velocity`.
    func steerHungActor(_ actor: ReferenceKey, velocity: SIMD3<Float>)
    /// Gives `actor` its weight back and throws it away from `caster`.
    func throwActor(_ actor: ReferenceKey, from caster: ReferenceKey, force: Float)
    func guidePath(for caster: ReferenceKey) -> MagicGuidePath
    /// What a disarm looks at on `key`. Nil for an actor that is not loaded.
    func disarmTarget(_ key: ReferenceKey) -> DisarmTarget?
    /// Drops the weapon in the right hand of `key` where the hand is. False when it cannot.
    func dropRightHandWeapon(of key: ReferenceKey) -> Bool
    /// Places the `HAZD` `hazard` at `point` of a path that runs along `direction`, for the
    /// guide effect `maker`. False when it cannot.
    @discardableResult
    func placeHazard(
        _ hazard: ReferenceKey, at point: SIMD3<Float>, along direction: SIMD3<Float>,
        madeBy maker: HazardMaker
    ) -> Bool
}

extension MagicArchetypeWorld {
    public func disarmTarget(_: ReferenceKey) -> DisarmTarget? {
        nil
    }

    public func dropRightHandWeapon(of _: ReferenceKey) -> Bool {
        false
    }

    public func commandActor(_: ReferenceKey, for _: ReferenceKey) {}

    public func putWeaponsAway(of _: ReferenceKey) {}

    public func markEaten(_: ReferenceKey) {}

    public func aimRay(of _: ReferenceKey) -> MagicAimRay? {
        nil
    }

    public func telekinesisTargets(
        for _: ReferenceKey, within _: Float, limit _: Int
    ) -> [ReferenceKey] {
        []
    }

    public func heldBody(_: ReferenceKey) -> MagicHeldBody? {
        nil
    }

    public func pushBody(_: ReferenceKey, impulse _: SIMD3<Float>) {}

    public func nearestHit(
        along _: MagicAimRay, within _: Float, ignoring _: [ReferenceKey]
    ) -> Float? {
        nil
    }

    public var playerHandHolds: Bool {
        false
    }

    public func emptyPlayerHand() {}

    public func telekinesisSound(throwing _: Bool) -> FormID? {
        nil
    }

    public func hangActor(_: ReferenceKey) -> MagicActorHang {
        .refused
    }

    public func steerHungActor(_: ReferenceKey, velocity _: SIMD3<Float>) {}

    public func throwActor(_: ReferenceKey, from _: ReferenceKey, force _: Float) {}

    public func guidePath(for _: ReferenceKey) -> MagicGuidePath {
        .noMarker
    }

    @discardableResult
    public func placeHazard(
        _: ReferenceKey, at _: SIMD3<Float>, along _: SIMD3<Float>, madeBy _: HazardMaker
    ) -> Bool {
        false
    }
}
