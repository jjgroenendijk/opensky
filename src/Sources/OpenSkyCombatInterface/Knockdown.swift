import Foundation
import OpenSkyFormatsESM
import simd

/// The numbers of `GetKnockedStateEnum`. Nothing was found that sets 4. See
/// docs/skyrim/scripting/condition-functions-states.md#knock-state-recoil-stagger-and-bleedout.
nonisolated public enum KnockedState: Int, Equatable, Sendable {
    case standing = 0
    case lying = 1
    /// Knocked, until the ragdoll takes over.
    case knocked = 2
    case paralysed = 3
    /// The get-up has begun, and the ragdoll blends to the clip.
    case rising = 5
    /// The get-up clip plays, from `GetUpStart` to `GetUpEnd`.
    case gettingUp = 6
}

nonisolated public enum KnockdownPhase: Equatable, Sendable {
    /// On the ground, with the seconds left before it gets up anyway.
    case down(remaining: Float)
    /// Getting up: the ragdoll pose fades out over `duration` seconds.
    case gettingUp(elapsed: Float, duration: Float)
}
