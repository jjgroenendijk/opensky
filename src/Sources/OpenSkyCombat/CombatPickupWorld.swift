// What the combat loop asks of the world when a fighter picks up a weapon
// (docs/skyrim/combat/weapon-pickup.md).

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface
import simd

/// The clip of one pick-up.
nonisolated public enum CombatPickupClip: Equatable, Sendable {
    /// The files of the clip are not here yet.
    case loading
    /// `takesAt` is nil for a clip without the `PickUp` event.
    case playing(takesAt: Float?, seconds: Float)
    case none
}

nonisolated public enum CombatPickupTake: Equatable, Sendable {
    case taken
    /// The holder is locked and not the fighter's to use.
    case refused
    /// The thing is gone.
    case gone
}

/// One weapon, or the arrows of a bow, that a fighter goes to.
nonisolated public struct CombatPickupGoal: Equatable, Sendable {
    public let reference: ReferenceKey
    public let item: FormID
    public let point: SIMD3<Float>
    /// How near the fighter must come, without its own radius.
    let radius: Float
    public let isOnGround: Bool

    init(_ place: CombatWeaponPlace) {
        reference = place.reference
        item = place.item
        point = place.point
        radius = place.radius
        isOnGround = place.isOnGround
    }

    init(_ arrows: CombatWeaponPlace.Arrows) {
        reference = arrows.reference
        item = arrows.item
        point = arrows.point
        radius = arrows.radius
        isOnGround = true
    }
}

@MainActor
public protocol CombatPickupCalls {
    /// Whether the race of `key` uses equipment and picks up items.
    func mayPickUp(_ key: ReferenceKey) -> Bool
    /// The length of the path that `key` takes for `walk`, or nil without one.
    func walkLength(of key: ReferenceKey, _ walk: CombatWalk) -> Float?
    /// Whether the thing still lies there, or its holder still has it.
    func isThere(_ goal: CombatPickupGoal) -> Bool
    /// Plays the pick-up of `key`, and the open sound of a container.
    func play(_ goal: CombatPickupGoal, by key: ReferenceKey) -> CombatPickupClip
    /// `asTeammate` runs the theft rules of the player.
    func take(_ goal: CombatPickupGoal, by key: ReferenceKey, asTeammate: Bool) -> CombatPickupTake
}

public protocol CombatPickupPort: CombatPickupCalls {
    /// Every weapon within `reach` of `feet` that `key` may take, a bow with its arrows.
    func weapons(
        near feet: SIMD3<Float>, within reach: Float, for key: ReferenceKey
    ) -> [CombatWeaponPlace]
    /// `item` as a staff that `key` could cast from, or nil.
    func staff(_ item: FormID, of key: ReferenceKey) -> NPCMagicSource?
}

/// `CombatPickupPort` with each weapon as its finder could use it.
@MainActor
public protocol CombatPickupWorld: CombatPickupCalls {
    /// The same weapons as `key` could use them against `target`.
    func found(
        by actor: CombatActorObservation, within reach: Float, against target: ReferenceKey
    ) -> [CombatFoundWeapon]
}

/// A world where nothing lies about.
public struct NoCombatPickups: CombatPickupPort, CombatPickupWorld {
    public init() {}

    public func mayPickUp(_: ReferenceKey) -> Bool {
        false
    }

    public func walkLength(of _: ReferenceKey, _: CombatWalk) -> Float? {
        nil
    }

    public func isThere(_: CombatPickupGoal) -> Bool {
        false
    }

    public func play(_: CombatPickupGoal, by _: ReferenceKey) -> CombatPickupClip {
        .none
    }

    public func take(
        _: CombatPickupGoal, by _: ReferenceKey, asTeammate _: Bool
    ) -> CombatPickupTake {
        .gone
    }

    public func found(
        by _: CombatActorObservation, within _: Float, against _: ReferenceKey
    ) -> [CombatFoundWeapon] {
        []
    }

    public func weapons(
        near _: SIMD3<Float>, within _: Float, for _: ReferenceKey
    ) -> [CombatWeaponPlace] {
        []
    }

    public func staff(_: FormID, of _: ReferenceKey) -> NPCMagicSource? {
        nil
    }
}
