// How the model of a projectile stands: its Y axis along the flight, the point at the origin.

import OpenSkyFormatsCore
public import simd

nonisolated public enum ProjectilePose {
    /// The model at `position`, facing along `flight`.
    public static func matrix(
        at position: SIMD3<Float>, along flight: SIMD3<Float>, scale: Float
    ) -> float4x4 {
        MatrixMath.actorPlacement(
            position: position,
            rotation: clamped(ExplosionObjectPlacement.rotation(facing: flight)),
            scale: scale
        )
    }

    /// The same turn as the angles of a placed reference.
    public static func angles(along flight: SIMD3<Float>) -> SIMD3<Float> {
        MatrixMath.eulerAngles(of: MatrixMath.orientation(
            of: matrix(at: .zero, along: flight, scale: 1)
        ))
    }

    private static func clamped(_ rotation: SIMD3<Float>) -> SIMD3<Float> {
        let limit = ProjectileFlight.largestPitch
        return SIMD3(min(max(rotation.x, -limit), limit), rotation.y, rotation.z)
    }
}
