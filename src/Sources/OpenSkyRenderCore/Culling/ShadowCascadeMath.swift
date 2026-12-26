// Fits the sun's shadow cascades to the camera view (docs/skyrim/rendering/shadows.md#the-slices).
// Pure geometry in the conventions of MatrixMath: right-handed, clip z 0 to 1, world Z up.

import OpenSkyFormatsCore
public import simd

/// One sun-shadow cascade: its light-space transform and the slice of the view it covers.
nonisolated public struct ShadowCascade: Sendable {
    public var viewProjection: simd_float4x4
    /// The same view with its near plane at the light's eye. It decides what casts; a caster in
    /// front of `viewProjection`'s near plane is flattened onto that plane.
    public var casterViewProjection: simd_float4x4
    /// Distances along the view. A slice starts before the end of the one in front of it.
    public var splitNear: Float
    public var splitFar: Float
    /// Taken off a receiver's depth, as a share of the view's depth range.
    public var depthBias: Float

    public init(
        viewProjection: simd_float4x4,
        casterViewProjection: simd_float4x4? = nil,
        splitNear: Float,
        splitFar: Float,
        depthBias: Float = 0
    ) {
        self.viewProjection = viewProjection
        self.casterViewProjection = casterViewProjection ?? viewProjection
        self.splitNear = splitNear
        self.splitFar = splitFar
        self.depthBias = depthBias
    }
}

/// Camera, sun, and map settings for `ShadowCascadeMath.makeCascades`.
/// Slice 0 starts at `nearPlane`; `shadowDistance` is the overall far bound.
nonisolated public struct ShadowCascadeRequest: Sendable {
    public var cameraToWorld: simd_float4x4
    public var fovYRadians: Float
    public var aspectRatio: Float
    public var nearPlane: Float
    public var shadowDistance: Float
    public var sunDirection: SIMD3<Float>
    public var cascadeCount: Int
    public var shadowMapResolution: Int
    /// Every cascade after the first grows by this share of its radius on each
    /// side, so its map still covers the view after the camera moves a little.
    public var farCascadeMargin: Float = 0

    public init(
        cameraToWorld: simd_float4x4,
        fovYRadians: Float,
        aspectRatio: Float,
        nearPlane: Float,
        shadowDistance: Float,
        sunDirection: SIMD3<Float>,
        cascadeCount: Int,
        shadowMapResolution: Int
    ) {
        self.cameraToWorld = cameraToWorld
        self.fovYRadians = fovYRadians
        self.aspectRatio = aspectRatio
        self.nearPlane = nearPlane
        self.shadowDistance = shadowDistance
        self.sunDirection = sunDirection
        self.cascadeCount = cascadeCount
        self.shadowMapResolution = shadowMapResolution
    }
}

nonisolated public enum ShadowCascadeMath: Sendable {
    /// The length of the first slice, before the mean that places its end.
    public static let firstSlice: Float = 1250
    /// Two slices share this much of the view, where their shadows blend.
    public static let overlap: Float = 100
    /// The light's eye sits this far behind the camera.
    public static let eyeDistance: Float = 15000
    /// Room before and after the slice in the depth range.
    static let depthRoom: Float = 20
    static let firstBias: Float = 60 * 0.00025 * 0.3
    static let laterBias: Float = 60.0 / 12000

    /// The far end of each slice, the overlap included.
    public static func splitDistances(near: Float, far: Float, count: Int) -> [Float] {
        let steps = max(count, 1)
        let safeNear = max(near, 1e-4)
        let safeFar = max(far, safeNear * (1 + 1e-4))
        let first = min(firstSlice, safeFar / Float(steps)) / safeFar
        return (0 ..< steps).map { step in
            let share = steps == 1 ? 1 : first + (1 - first) * Float(step) / Float(steps - 1)
            let uniform = safeNear + (safeFar - safeNear) * share
            let logarithmic = safeNear * powf(safeFar / safeNear, share)
            return (uniform + logarithmic) / 2 + overlap
        }
    }

    /// One parallel view along the sun per slice of the camera's view.
    public static func makeCascades(_ request: ShadowCascadeRequest) -> [ShadowCascade] {
        let count = max(request.cascadeCount, 1)
        let sun = normalizedSun(request.sunDirection)
        let light = MatrixMath.lookAt(eye: .zero, target: sun, up: lightUp(sun))
        let splits = splitDistances(
            near: request.nearPlane, far: request.shadowDistance, count: count
        )
        return (0 ..< count).map { index in
            fitCascade(
                request,
                slice: (
                    index == 0 ? request.nearPlane : splits[index - 1] - overlap, splits[index]
                ),
                light: light,
                isFirst: index == 0
            )
        }
    }

    // MARK: - Internal helpers (also used by tests to reconstruct the fit)

    /// Light-space up vector: world Z-up, switched to +X when the sun points
    /// (anti)parallel to Z so `lookAt` never degenerates.
    public static func lightUp(_ sunDirection: SIMD3<Float>) -> SIMD3<Float> {
        let zUp = SIMD3<Float>(0, 0, 1)
        return abs(simd_dot(sunDirection, zUp)) > 0.99 ? SIMD3<Float>(1, 0, 0) : zUp
    }

    /// Unit sun-travel direction; falls back to straight-down for a zero vector.
    public static func normalizedSun(_ sunDirection: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(sunDirection)
        return length > 1e-6 ? sunDirection / length : SIMD3<Float>(0, 0, -1)
    }

    /// Eight world-space corners of the camera-frustum slice `[sliceNear, sliceFar]`.
    public static func sliceCorners(
        cameraToWorld: simd_float4x4,
        tanHalfFovY: Float,
        aspectRatio: Float,
        slice: (near: Float, far: Float)
    ) -> [SIMD3<Float>] {
        var corners: [SIMD3<Float>] = []
        corners.reserveCapacity(8)
        for depth in [slice.near, slice.far] {
            let halfHeight = depth * tanHalfFovY
            let halfWidth = halfHeight * aspectRatio
            for signY in [Float(-1), 1] {
                for signX in [Float(-1), 1] {
                    let eye = SIMD4<Float>(signX * halfWidth, signY * halfHeight, -depth, 1)
                    let world = cameraToWorld * eye
                    corners.append(SIMD3<Float>(world.x, world.y, world.z))
                }
            }
        }
        return corners
    }

    /// Bounding sphere (centroid + enclosing radius) of the slice corners.
    public static func boundingSphere(_ corners: [SIMD3<Float>])
        -> (center: SIMD3<Float>, radius: Float)
    {
        var center = SIMD3<Float>(0, 0, 0)
        for corner in corners {
            center += corner
        }
        center /= Float(max(corners.count, 1))
        var radius: Float = 0
        for corner in corners {
            radius = max(radius, simd_length(corner - center))
        }
        return (center, max(radius, 1e-4))
    }

    /// The slice's square view. Its side comes from the slice's shape alone, so it keeps its size
    /// as
    /// the camera turns, and its corner moves in whole texels of the world.
    static func fitCascade(
        _ request: ShadowCascadeRequest,
        slice: (near: Float, far: Float),
        light: simd_float4x4,
        isFirst: Bool
    ) -> ShadowCascade {
        let own = corners(of: slice, in: request, cameraToWorld: matrix_identity_float4x4)
        let sphere = boundingSphere(own)
        let pad = isFirst ? 0 : sphere.radius * max(request.farCascadeMargin, 0)
        let side = 2 * (sphere.radius + pad)
        let texel = side / Float(max(request.shadowMapResolution, 1))
        let centre = light * request.cameraToWorld * SIMD4(sphere.center, 1)
        let left = ((centre.x - side / 2) / texel).rounded(.down) * texel
        let bottom = ((centre.y - side / 2) / texel).rounded(.down) * texel
        // The light looks down its own -z, so a depth is -z.
        let depths = own.map { -(light * request.cameraToWorld * SIMD4($0, 1)).z }
        let near = (depths.min() ?? 0) - depthRoom
        let far = (depths.max() ?? 0) + depthRoom
        let eye = -(light * request.cameraToWorld.columns.3).z - eyeDistance
        func view(from start: Float) -> simd_float4x4 {
            MatrixMath.orthographic(OrthographicBounds(
                left: left, right: left + side + 2 * texel,
                bottom: bottom, top: bottom + side + 2 * texel,
                nearZ: start, farZ: far + pad
            )) * light
        }
        // The bias is a share of the unpadded range, so the margin does not make it larger.
        let share = isFirst ? firstBias : laterBias
        return ShadowCascade(
            viewProjection: view(from: near - pad),
            casterViewProjection: view(from: min(eye, near - pad)),
            splitNear: slice.near, splitFar: slice.far,
            depthBias: share * (far - near) / (far - near + 2 * pad)
        )
    }

    /// The slice's 8 corners under the request's field of view.
    static func corners(
        of slice: (near: Float, far: Float), in request: ShadowCascadeRequest,
        cameraToWorld: simd_float4x4
    ) -> [SIMD3<Float>] {
        sliceCorners(
            cameraToWorld: cameraToWorld,
            tanHalfFovY: tanf(max(request.fovYRadians, 1e-4) * 0.5),
            aspectRatio: request.aspectRatio,
            slice: slice
        )
    }
}
