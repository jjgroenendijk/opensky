// Persistent death: the component that keeps an actor dead after a reload. It is
// a one-way latch, separate from the regenerating actor values. Only the resting
// root transform is stored, not the bone pose, so a corpse reloads in its rest
// pose. See docs/skyrim/physics/ragdoll.md and docs/opensky/saves/runtime-state.md.

import OpenSkyFormatsCore
public import OpenSkyWorldState
import simd

/// One actor's death, and where its corpse ended up.
nonisolated public struct ActorDeathState: WorldStateComponent, Equatable, Sendable {
    /// Set once the actor's health reached zero and the death events were
    /// raised. Never cleared by damage or regeneration.
    public var isDead: Bool
    /// Where the ragdoll came to rest, in world space, or nil while it is still
    /// falling. A corpse that is still moving when its cell unloads keeps the
    /// last resting transform it recorded, exactly as a dynamic body does.
    public var restingTransform: ReferenceTransformOverride?
    /// Whether the corpse has been searched at least once, so a looted body can
    /// be told from an untouched one without reading its inventory.
    public var wasLooted: Bool
    /// The skeleton node a decapitation cut off, such as `NPC Head [Head]`, or nil.
    public var severedNode: String?
    /// Where the cut head came to rest, in world space, or nil while it still falls.
    public var severedHeadRest: ReferenceTransformOverride?
    /// A decapitation with gore off: the armour is on and the head is not cut.
    public var wearsDecapitationArmour: Bool

    /// A second decapitation of such an actor does nothing.
    public var isDecapitated: Bool {
        severedNode != nil || wearsDecapitationArmour
    }

    /// The value an actor takes the moment it dies, before anything has settled.
    public static let justDied = ActorDeathState(isDead: true)

    public static var componentKind: WorldStateComponentKind {
        .death
    }

    public init(
        isDead: Bool,
        restingTransform: ReferenceTransformOverride? = nil,
        wasLooted: Bool = false,
        severedNode: String? = nil,
        severedHeadRest: ReferenceTransformOverride? = nil,
        wearsDecapitationArmour: Bool = false
    ) {
        self.wearsDecapitationArmour = wearsDecapitationArmour
        self.severedHeadRest = severedHeadRest
        self.isDead = isDead
        self.restingTransform = restingTransform
        self.wasLooted = wasLooted
        self.severedNode = severedNode
    }

    /// This state with the ragdoll's settled root pose recorded.
    func settled(at position: SIMD3<Float>, orientation: simd_quatf) -> Self {
        var state = self
        state.restingTransform = ReferenceTransformOverride(
            position: position,
            rotation: MatrixMath.eulerAngles(of: orientation)
        )
        return state
    }

    /// This state marked as searched.
    public var looted: Self {
        var state = self
        state.wasLooted = true
        return state
    }
}

nonisolated extension WorldStateComponentKind {
    /// One actor's death and the resting transform its ragdoll settled at. A slot
    /// of its own rather than a field on `actorValues` because the two have
    /// different lifetimes: a current-health float is rewritten every regeneration
    /// step, while death is a latch nothing but a resurrection clears.
    public static let death = Self(rawValue: "death", order: 9)
}
