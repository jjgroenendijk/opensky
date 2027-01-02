public import OpenSkyFormatsESM
public import simd

/// Where the root body of a ragdoll puts its actor.
nonisolated public struct RagdollBodyPlace: Equatable, Sendable {
    public let position: SIMD3<Float>
    /// The Z angle of a reference: clockwise from north, in radians.
    public let heading: Float
    public let isAtRest: Bool

    public init(position: SIMD3<Float>, heading: Float, isAtRest: Bool) {
        self.position = position
        self.heading = heading
        self.isAtRest = isAtRest
    }
}

/// One change to the world outside the ragdoll domain.
nonisolated public enum RagdollCommand: Equatable, Sendable {
    /// An actor died this frame, so the kill camera may run.
    case actorDied(ReferenceKey)
    /// The bone matrices the scene draws, by bone name, keyed by the ACHR form ID.
    case publishPoses([UInt32: [String: float4x4]])
    /// The player body's simulated bones by name; empty returns the body to its graph.
    case publishPlayerRagdoll([String: float4x4])
    /// The bone matrices of each cut head, keyed by the ACHR form ID it came from.
    case publishSeveredHeads([UInt32: [String: float4x4]])
    /// The actor goes down. An essential one stops its fight; one in plain bleedout does not.
    case enterBleedout(ReferenceKey, isPlain: Bool)
    /// An actor in plain bleedout goes down: no new clip and no new script event.
    case goDown(ReferenceKey)
    /// The actor stands up with the health it has, or with all of it.
    case leaveBleedout(ReferenceKey, fillsHealth: Bool)
    /// A helpless essential actor at zero health gets a part of its base health.
    case spareHealth(ReferenceKey)
    /// A living actor fell as a ragdoll: it stops moving and fighting until it is up.
    case enterKnockdown(ReferenceKey)
    /// The actor starts its get-up clip, standing at `feet` and facing `yaw`, or as it
    /// faced when no neck bone shows the way.
    case getUp(ReferenceKey, feet: SIMD3<Float>, yaw: Float?)
    /// The actor, dead or knocked down, is where the root body of its ragdoll is.
    case followBody(ReferenceKey, RagdollBodyPlace)
    /// The knockdown is over: the actor stood up, died, or left the loaded cells.
    case endKnockdown(ReferenceKey)
    /// The get-up clip of a living actor ended, so its walk goes on.
    case stands(ReferenceKey)
}
