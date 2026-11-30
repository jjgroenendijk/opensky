public import simd

/// What the world adapters use of `PlayerFirstPersonRig`.
public protocol PlayerFirstPersonRigPort: AnyObject {
    associatedtype SkinnedPosePlayback: SkinnedPosePlaybackPort
    var animation: SkinnedPosePlayback { get }
    /// Where the arms hang in the world, off the eye.
    var transform: float4x4 { get }
}
