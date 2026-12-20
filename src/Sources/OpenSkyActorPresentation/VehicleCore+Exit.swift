// Where a cart rider stands once its exit idle ends. See docs/skyrim/world/vehicles.md.

public import OpenSkyWorldState
import simd

nonisolated extension VehicleCore {
    /// `pose` with its heading only: from the frame after `ExitCartBegin` a passenger is drawn
    /// with its own tilt, which is level, not the cart's (docs/skyrim/actors/actor-tilt.md).
    public static func upright(_ pose: ReferenceTransformOverride) -> ReferenceTransformOverride {
        ReferenceTransformOverride(
            position: pose.position, rotation: SIMD3(0, 0, pose.rotation.z), scale: pose.scale
        )
    }

    /// The body bone whose place the exit clip moves from the seat to the ground.
    static let bodyBone = "NPC COM [COM ]"

    /// The seat pose moved to where `body` stands, a bone in the rider's root frame, so
    /// the rider stays where the exit clip left it instead of at the cart's centre.
    /// `ground` answers the floor height under a point; without one the seat height stays.
    /// `start` moved by an exit clip's travel in its own frame (+x right, +y forward), height
    /// included, and turned by its counter-clockwise yaw. Upright, with no ground test.
    public static func travelled(
        _ start: ReferenceTransformOverride,
        by travel: VehicleRiderTravel
    ) -> ReferenceTransformOverride {
        let heading = start.rotation.z
        let forward = SIMD2(sin(heading), cos(heading))
        let right = SIMD2(forward.y, -forward.x)
        let step = right * travel.offset.x + forward * travel.offset.y
        return ReferenceTransformOverride(
            position: start.position + SIMD3(step.x, step.y, travel.offset.z),
            rotation: SIMD3(0, 0, heading - travel.yaw), scale: start.scale
        )
    }

    /// `pose` dropped onto the floor under it, as gravity drops a rider once its exit ends.
    /// Without a floor it keeps its height.
    public static func landed(
        _ pose: ReferenceTransformOverride,
        ground: (SIMD3<Float>) -> Float?
    ) -> ReferenceTransformOverride {
        guard let floor = ground(pose.position + SIMD3(0, 0, groundSearchHeight)) else {
            return pose
        }
        return ReferenceTransformOverride(
            position: SIMD3(pose.position.x, pose.position.y, floor),
            rotation: SIMD3(0, 0, pose.rotation.z), scale: pose.scale
        )
    }

    public static func standingPose(
        seat: ReferenceTransformOverride,
        body: VehicleRiderBody,
        ground: (SIMD3<Float>) -> Float?
    ) -> ReferenceTransformOverride {
        let world = matrix(seat) * SIMD4(body.position.x, body.position.y, 0, 1)
        var position = SIMD3(world.x, world.y, seat.position.z)
        let probe = position + SIMD3(0, 0, groundSearchHeight)
        if let floor = ground(probe) {
            position.z = floor
        }
        var rotation = SIMD3(0, 0, seat.rotation.z)
        if let forward = body.forward, abs(forward.x) + abs(forward.y) > 0.001 {
            // `angleZ` turns clockwise, and the bind pose faces +Y.
            rotation.z += atan2(forward.x, forward.y)
        }
        return ReferenceTransformOverride(position: position, rotation: rotation, scale: seat.scale)
    }
}

/// How far an idle's motion table has carried the rider's root: an offset in the frame
/// the idle started in, and a counter-clockwise turn in radians.
nonisolated public struct VehicleRiderTravel: Equatable, Sendable {
    public let offset: SIMD3<Float>
    public let yaw: Float

    public init(offset: SIMD3<Float>, yaw: Float) {
        self.offset = offset
        self.yaw = yaw
    }
}

/// Where a rider's body bone is and which way it faces, in the rider's root frame.
nonisolated public struct VehicleRiderBody: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let forward: SIMD3<Float>?

    init(position: SIMD3<Float>, forward: SIMD3<Float>? = nil) {
        self.position = position
        self.forward = forward
    }
}
