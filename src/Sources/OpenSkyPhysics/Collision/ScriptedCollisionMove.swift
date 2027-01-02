// The collision of an object that a script moves, such as a `TranslateTo` platform. A keyframed
// body follows the move and pushes loose bodies; a fixed one stays behind
// (docs/skyrim/scripting/papyrus-translation.md#pushing).

import OpenSkyFormatsCore
public import simd

nonisolated public struct ScriptedCollisionMove: Equatable, Sendable {
    /// Where the reference stands now, without scale.
    public let pose: float4x4
    /// Units per second.
    public let velocity: SIMD3<Float>
    /// Radians per second.
    public let angularVelocity: SIMD3<Float>

    public init(pose: float4x4, velocity: SIMD3<Float>, angularVelocity: SIMD3<Float>) {
        self.pose = pose
        self.velocity = velocity
        self.angularVelocity = angularVelocity
    }

    private var isStill: Bool {
        velocity == .zero && angularVelocity == .zero
    }

    /// `shape`, as the build placed it, where the move has brought it. The result names no
    /// keyframed body, which tells it from a built shape.
    public func moved(_ shape: StaticCollisionShape) -> StaticCollisionShape {
        guard let body = shape.keyframed else { return shape }
        let delta = pose * body.placement.inverse
        var moved = StaticCollisionShape(
            reference: shape.reference, transform: delta * shape.transform,
            geometry: shape.geometry, bounds: shape.bounds.transformed(by: delta),
            material: shape.material
        )
        moved.layer = shape.layer
        moved.isMeshTree = shape.isMeshTree
        moved.welding = shape.welding
        // A body that would be too fast is only placed, so it does not push.
        if
            !isStill, simd_length(velocity) <= body.maximumLinearSpeed,
            simd_length(angularVelocity) <= body.maximumAngularSpeed
        {
            let origin = pose.columns.3
            moved.motion = SurfaceMotion(
                origin: SIMD3(origin.x, origin.y, origin.z), linear: velocity,
                angular: angularVelocity
            )
        }
        return moved
    }
}

nonisolated extension DynamicBodyWorld {
    /// Wakes the bodies that a moving `shape` may touch. A body at rest looks for no contacts.
    public mutating func wakeBodies(near shape: StaticCollisionShape) {
        guard shape.motion != nil else { return }
        for index in bodies.indices where bodies[index].isSleeping {
            let reach = SIMD3<Float>(
                repeating: bodies[index].definition.boundingRadius + DynamicBody.contactMargin
            )
            let position = bodies[index].position
            if shape.bounds.overlaps(ModelBounds(min: position - reach, max: position + reach)) {
                bodies[index].wake()
            }
        }
    }
}
