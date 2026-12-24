// Column-major, right-handed matrix helpers for the render pipeline.
// Conventions match Metal clip space: z in [0, 1], camera looks down -z.
// World space is Skyrim's Z-up right-handed basis at native units; see
// docs/skyrim/world/coordinates.md for the binding conventions.

public import simd

nonisolated public enum MatrixMath: Sendable {
    /// Basis change from Skyrim Z-up world axes to Metal-style y-up:
    /// (x, y, z) -> (x, z, -y). Proper rotation (det +1), no reflection.
    static let zUpToYUp = float4x4(columns: (
        SIMD4<Float>(1, 0, 0, 0),
        SIMD4<Float>(0, 0, -1, 0),
        SIMD4<Float>(0, 1, 0, 0),
        SIMD4<Float>(0, 0, 0, 1)
    ))

    public static func radians(fromDegrees degrees: Float) -> Float {
        degrees / 180 * .pi
    }

    /// The inverse, for a control that presents an angle in degrees over a
    /// value the engine keeps in radians.
    public static func degrees(fromRadians radians: Float) -> Float {
        radians / .pi * 180
    }

    /// One whole turn, in radians.
    static let fullTurn: Float = 2 * .pi

    /// Degrees in -180...180, for a readout of a heading that can wind past one turn.
    public static func signedDegrees(fromRadians radians: Float) -> Float {
        remainder(degrees(fromRadians: radians), 360)
    }

    /// Rodrigues rotation about an arbitrary axis.
    public static func rotation(radians: Float, axis: SIMD3<Float>) -> float4x4 {
        let unit = simd_normalize(axis)
        let ct = cosf(radians)
        let st = sinf(radians)
        let ci = 1 - ct
        let x = unit.x
        let y = unit.y
        let z = unit.z
        return float4x4(columns: (
            SIMD4<Float>(ct + x * x * ci, y * x * ci + z * st, z * x * ci - y * st, 0),
            SIMD4<Float>(x * y * ci - z * st, ct + y * y * ci, z * y * ci + x * st, 0),
            SIMD4<Float>(x * z * ci + y * st, y * z * ci - x * st, ct + z * z * ci, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    /// Counter-clockwise rotation about +X (viewed from the positive axis end).
    public static func rotationX(radians: Float) -> float4x4 {
        let ct = cosf(radians)
        let st = sinf(radians)
        return float4x4(columns: (
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, ct, st, 0),
            SIMD4<Float>(0, -st, ct, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    /// Counter-clockwise rotation about +Y.
    public static func rotationY(radians: Float) -> float4x4 {
        let ct = cosf(radians)
        let st = sinf(radians)
        return float4x4(columns: (
            SIMD4<Float>(ct, 0, -st, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(st, 0, ct, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    /// Counter-clockwise rotation about +Z.
    public static func rotationZ(radians: Float) -> float4x4 {
        let ct = cosf(radians)
        let st = sinf(radians)
        return float4x4(columns: (
            SIMD4<Float>(ct, st, 0, 0),
            SIMD4<Float>(-st, ct, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    public static func translation(_ offset: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4<Float>(offset.x, offset.y, offset.z, 1)
        return matrix
    }

    public static func scale(uniform factor: Float) -> float4x4 {
        float4x4(diagonal: SIMD4<Float>(factor, factor, factor, 1))
    }

    /// Right-handed view matrix: eye space has +x right, +y up, camera looking
    /// down -z. Works directly with Z-up world vectors — pass `up` = +Z and the
    /// Z-up -> y-up basis change falls out of the orthonormal construction.
    /// `up` must not be parallel to the view direction.
    public static func lookAt(
        eye: SIMD3<Float>,
        target: SIMD3<Float>,
        up: SIMD3<Float>
    ) -> float4x4 {
        let forward = simd_normalize(target - eye)
        let right = simd_normalize(simd_cross(forward, up))
        let trueUp = simd_cross(right, forward)
        return float4x4(columns: (
            SIMD4<Float>(right.x, trueUp.x, -forward.x, 0),
            SIMD4<Float>(right.y, trueUp.y, -forward.y, 0),
            SIMD4<Float>(right.z, trueUp.z, -forward.z, 0),
            SIMD4<Float>(
                -simd_dot(right, eye),
                -simd_dot(trueUp, eye),
                simd_dot(forward, eye),
                1
            )
        ))
    }

    /// World transform of a placed reference (REFR): T * Rx(-x) * Ry(-y) * Rz(-z) * S.
    /// Bethesda angles turn clockwise seen from the positive axis end, so they are
    /// negated; Z is innermost. Why this order: docs/skyrim/world/coordinates.md.
    public static func placement(
        position: SIMD3<Float>,
        rotation: SIMD3<Float>,
        scale: Float
    ) -> float4x4 {
        translation(position)
            * rotationX(radians: -rotation.x)
            * rotationY(radians: -rotation.y)
            * rotationZ(radians: -rotation.z)
            * Self.scale(uniform: scale)
    }

    /// The turn of `transform` without its scale.
    public static func orientation(of transform: float4x4) -> simd_quatf {
        let axes = [transform.columns.0, transform.columns.1, transform.columns.2].map {
            simd_normalize(SIMD3($0.x, $0.y, $0.z))
        }
        return simd_quatf(float3x3(axes))
    }

    /// The euler triple whose `Rx(-x) * Ry(-y) * Rz(-z)` reproduces `orientation`,
    /// so a rigid body's quaternion can persist as record euler angles.
    /// Y comes back in `-pi/2 ... pi/2`; at gimbal lock X is pinned to zero.
    public static func eulerAngles(of orientation: simd_quatf) -> SIMD3<Float> {
        let matrix = float3x3(orientation)
        // matrix[column][row]; the derivation below reads row-major.
        let row0Column2 = matrix[2][0]
        let pitch = asinf(Swift.min(Swift.max(row0Column2, -1), 1))
        let yaw: Float
        let roll: Float
        if abs(row0Column2) < 0.999_99 {
            yaw = atan2f(-matrix[1][0], matrix[0][0])
            roll = atan2f(-matrix[2][1], matrix[2][2])
        } else {
            yaw = atan2f(matrix[0][1], matrix[1][1])
            roll = 0
        }
        return SIMD3<Float>(-roll, -pitch, -yaw)
    }

    /// An actor's root as the game draws it: the heading `rotation.z` first, then the tilt
    /// pitch `rotation.x` about the body's own right axis, then the tilt roll `rotation.y`
    /// about its own forward axis (docs/skyrim/actors/actor-tilt.md#how-the-tilt-is-drawn).
    public static func actorPlacement(
        position: SIMD3<Float>,
        rotation: SIMD3<Float>,
        scale: Float
    ) -> float4x4 {
        translation(position)
            * rotationZ(radians: -rotation.z)
            * rotationX(radians: -rotation.x)
            * rotationY(radians: -rotation.y)
            * Self.scale(uniform: scale)
    }

    /// The tilt pitch, tilt roll, and heading whose `actorPlacement` reproduces
    /// `orientation`. The pitch comes back in `-pi/2 ... pi/2`; at gimbal lock the roll is 0.
    public static func actorAngles(of orientation: simd_quatf) -> SIMD3<Float> {
        let matrix = float3x3(orientation)
        let sinePitch = Swift.min(Swift.max(matrix[1][2], -1), 1)
        let pitch = asinf(sinePitch)
        let heading: Float
        let roll: Float
        if abs(sinePitch) < 0.999_99 {
            roll = atan2f(-matrix[0][2], matrix[2][2])
            heading = atan2f(-matrix[1][0], matrix[1][1])
        } else {
            roll = 0
            heading = atan2f(matrix[0][1], matrix[0][0])
        }
        return SIMD3<Float>(-pitch, -roll, -heading)
    }

    /// Normal-transform matrix: inverse-transpose of `matrix`, correct for
    /// world-space normals under non-uniform scale. Multiply with w = 0
    /// vectors and take xyz. Singular input (zero scale — pathological
    /// external data) falls back to identity instead of producing NaNs.
    public static func normalMatrix(_ matrix: float4x4) -> float4x4 {
        guard abs(matrix.determinant) > .ulpOfOne else { return matrix_identity_float4x4 }
        return matrix.inverse.transpose
    }

    /// The field of view whose half-angle tangent is `share` of `fovYRadians`'s: a zoom.
    public static func zoomedFieldOfView(_ fovYRadians: Float, share: Float) -> Float {
        guard share.isFinite, share > 0, share < 1 else { return fovYRadians }
        return 2 * atanf(tanf(fovYRadians / 2) * share)
    }

    /// Right-handed perspective projection mapping z to Metal's [0, 1] range.
    public static func perspective(
        fovYRadians: Float,
        aspectRatio: Float,
        nearZ: Float,
        farZ: Float
    ) -> float4x4 {
        let ys = 1 / tanf(fovYRadians * 0.5)
        let xs = ys / aspectRatio
        let zs = farZ / (nearZ - farZ)
        return float4x4(columns: (
            SIMD4<Float>(xs, 0, 0, 0),
            SIMD4<Float>(0, ys, 0, 0),
            SIMD4<Float>(0, 0, zs, -1),
            SIMD4<Float>(0, 0, zs * nearZ, 0)
        ))
    }

    /// Right-handed orthographic projection mapping z to Metal's [0, 1] range.
    /// Eye z in [-farZ, -nearZ] maps to clip z in [0, 1]; x and y map to [-1, 1].
    public static func orthographic(_ bounds: OrthographicBounds) -> float4x4 {
        let rml = bounds.right - bounds.left
        let tmb = bounds.top - bounds.bottom
        let nmf = bounds.nearZ - bounds.farZ
        return float4x4(columns: (
            SIMD4<Float>(2 / rml, 0, 0, 0),
            SIMD4<Float>(0, 2 / tmb, 0, 0),
            SIMD4<Float>(0, 0, 1 / nmf, 0),
            SIMD4<Float>(
                -(bounds.right + bounds.left) / rml,
                -(bounds.top + bounds.bottom) / tmb,
                bounds.nearZ / nmf,
                1
            )
        ))
    }
}

/// The eye-space box an orthographic projection maps to clip space.
nonisolated public struct OrthographicBounds: Equatable, Sendable {
    public var left: Float
    public var right: Float
    public var bottom: Float
    public var top: Float
    public var nearZ: Float
    public var farZ: Float

    public init(left: Float, right: Float, bottom: Float, top: Float, nearZ: Float, farZ: Float) {
        self.left = left
        self.right = right
        self.bottom = bottom
        self.top = top
        self.nearZ = nearZ
        self.farZ = farZ
    }
}
