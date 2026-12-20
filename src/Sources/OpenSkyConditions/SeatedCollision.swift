// How sitting in furniture or riding a vehicle changes an actor's collision, and how
// getting up undoes it. See docs/skyrim/world/furniture.md#sitting-down-and-standing-up.

import Foundation
public import OpenSkyFormatsESM

/// What an actor's body and character controller collide as.
nonisolated public struct ActorCollisionState: Equatable, Sendable {
    /// Layer 8, `BIPED`.
    public static let bipedLayer: UInt8 = 8
    /// Layer 33, `BIPED_NO_CC`: a body no character controller collides with.
    public static let bipedNoControllerLayer: UInt8 = 33

    public var bodyLayer: UInt8
    /// The furniture or vehicle whose collision group the body is in, so the two do not
    /// collide with each other.
    public var group: ReferenceKey?
    /// The body follows the animation and takes no forces.
    public var isKeyframed: Bool
    /// False while the character controller collides with nothing.
    public var controllerCollides: Bool

    /// An actor on its feet. A race with `DATA` flag `0x40000` keeps layer 33.
    public static func standing(usesNoControllerLayer: Bool) -> Self {
        Self(
            bodyLayer: usesNoControllerLayer ? bipedNoControllerLayer : bipedLayer,
            group: nil, isKeyframed: false, controllerCollides: true
        )
    }

    /// An actor seated in furniture or riding a vehicle.
    public static func seated(in group: ReferenceKey?) -> Self {
        Self(
            bodyLayer: bipedNoControllerLayer, group: group, isKeyframed: true,
            controllerCollides: false
        )
    }
}

nonisolated public enum SeatedCollisionRule {
    /// Whether a sit state change turns the seated collision on. The game does it on
    /// sit state 1, and on a direct change from 0 to 3. OpenSky starts an entry at sit
    /// state 2, so every change away from 0 counts.
    public static func sitsDown(
        from old: FurnitureUse.SitState, to new: FurnitureUse.SitState
    ) -> Bool {
        new == .loading || (old == .notSitting && new != .notSitting)
    }

    /// Getting up, which undoes the seated collision.
    public static func getsUp(
        from old: FurnitureUse.SitState, to new: FurnitureUse.SitState
    ) -> Bool {
        old != .notSitting && new == .notSitting
    }
}

/// Which actors have the seated collision now, from their sit state changes.
nonisolated public struct SeatedCollisionLedger: Equatable, Sendable {
    /// The furniture each seated actor's body shares a collision group with.
    public private(set) var groups: [ReferenceKey: ReferenceKey?] = [:]

    public init() {}

    public mutating func note(
        _ actor: ReferenceKey, from old: FurnitureUse.SitState, to new: FurnitureUse.SitState,
        furniture: ReferenceKey?
    ) {
        if SeatedCollisionRule.getsUp(from: old, to: new) {
            groups[actor] = nil
        } else if SeatedCollisionRule.sitsDown(from: old, to: new) {
            groups[actor] = .some(furniture)
        }
    }

    /// Applies every sit state change between two sets of furniture uses.
    public mutating func note(
        from old: [ReferenceKey: FurnitureUse], to new: [ReferenceKey: FurnitureUse]
    ) {
        for actor in Set(old.keys).union(new.keys) {
            let before = old[actor]?.sitState ?? .notSitting
            let after = new[actor]?.sitState ?? .notSitting
            guard before != after else { continue }
            note(actor, from: before, to: after, furniture: new[actor]?.furniture)
        }
    }

    /// The actor's collision. A vehicle the actor rides counts as a seat, as
    /// `SetVehicle` does the same change.
    public func state(
        of actor: ReferenceKey, vehicle: ReferenceKey? = nil, usesNoControllerLayer: Bool = false
    ) -> ActorCollisionState {
        if let vehicle {
            return .seated(in: vehicle)
        }
        if let group = groups[actor] {
            return .seated(in: group)
        }
        return .standing(usesNoControllerLayer: usesNoControllerLayer)
    }
}
