import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyWorldState
public import simd

/// One follower's carrier and how it sits there.
nonisolated public struct VehicleLink: Equatable, Sendable {
    public let carrier: ReferenceKey
    public var seat: VehicleSeat

    public init(
        carrier: ReferenceKey,
        seat: VehicleSeat
    ) {
        self.carrier = carrier
        self.seat = seat
    }
}

/// How a follower sits on its carrier.
nonisolated public enum VehicleSeat: Equatable, Sendable {
    /// A fixed pose in the carrier's frame.
    case fixed(float4x4)
    /// On a bone of the carrier's live pose, such as a horse's `SaddleBone`.
    case bone(String)
    /// Where the paired clip that takes the rider on or off its mount puts it.
    case clip(VehicleClipSeat)
    /// Pulled by the carrier, as a cart behind its horse: where it stood last frame.
    case towed(float4x4)
}

/// A rider that a paired clip carries on or off its mount.
nonisolated public struct VehicleClipSeat: Equatable, Sendable {
    /// Where the mount stood when the clip began. The clip does not follow a mount that moves.
    public var mountStart: float4x4?
    /// The rider's place at the last frame, which holds while the graph plays no paired clip.
    public var pose: float4x4

    public init(pose: float4x4) {
        self.pose = pose
    }
}

/// A towed follower in one frame: where it stood, and the bone of the carrier that pulls it.
nonisolated public struct VehicleTowFrame: Sendable {
    public let follower: ReferenceKey
    public let pose: float4x4
    /// Nil while the carrier's skeleton loads.
    public let bone: float4x4?

    public init(follower: ReferenceKey, pose: float4x4, bone: float4x4?) {
        self.follower = follower
        self.pose = pose
        self.bone = bone
    }
}
