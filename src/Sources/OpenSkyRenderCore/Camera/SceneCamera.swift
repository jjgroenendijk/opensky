// Camera and light parameters the renderer folds into FrameUniforms. The app injects a
// framing camera for a built cell.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyShaderTypes
import simd

nonisolated public struct SceneCamera: Sendable {
    public let eye: SIMD3<Float>
    public let target: SIMD3<Float>
    /// Direction sunlight travels (unit vector).
    public let sunDirection: SIMD3<Float>
    public let sunColor: SIMD3<Float>
    public let ambientColor: SIMD3<Float>
    /// Actor-origin pose for an XTEL camera. Free-fly uses `eye` verbatim;
    /// walk mode raises this feet position by capsule eye height.
    public let walkFeetPosition: SIMD3<Float>?

    public init(
        eye: SIMD3<Float>,
        target: SIMD3<Float>,
        sunDirection: SIMD3<Float>,
        sunColor: SIMD3<Float>,
        ambientColor: SIMD3<Float>,
        walkFeetPosition: SIMD3<Float>? = nil
    ) {
        self.eye = eye
        self.target = target
        self.sunDirection = sunDirection
        self.sunColor = sunColor
        self.ambientColor = ambientColor
        self.walkFeetPosition = walkFeetPosition
    }

    /// The light a framed cell or the demo scene uses when no weather lights it.
    public static let defaultSunDirection = simd_normalize(SIMD3<Float>(0.4, 0.35, -0.85))
    public static let defaultSunColor = SIMD3<Float>(1.0, 0.97, 0.88)
    public static let defaultAmbientColor = SIMD3<Float>(0.22, 0.24, 0.28)

    /// Vertical fov the renderer projects with — framing distance derives
    /// from it so the framed box fits on screen at any aspect >= 1.
    private static let fovYRadians = FirstPersonCamera.defaultFOVYRadians

    /// Eye offset direction from the bounds center: south-west (-x, -y) and
    /// above (+z), matching the demo vantage. The demo sun sits in the
    /// south-west sky, so faces toward this camera are the lit ones.
    private static let eyeDirection = simd_normalize(SIMD3<Float>(-1, -1, 0.7))

    /// Frames a Z-up world AABB: target = box center, eye pushed along
    /// `eyeDirection` far enough that the sphere enclosing the box fits the
    /// vertical fov (radius / sin(fov / 2)), with a 1.1 margin so silhouettes
    /// clear the frame edge. Sun/ambient reuse the demo values. Degenerate
    /// (near-point) bounds fall back to a minimum distance so the camera
    /// never sits on its target.
    public static func framing(bounds: (min: SIMD3<Float>, max: SIMD3<Float>)) -> SceneCamera {
        framing(bounds: bounds, from: eyeDirection)
    }

    /// Frames the box from `direction` (from the box center toward the eye). A nil
    /// `distance` fits the box as `framing(bounds:)` does.
    public static func framing(
        bounds: (min: SIMD3<Float>, max: SIMD3<Float>),
        from direction: SIMD3<Float>,
        distance: Float? = nil
    ) -> SceneCamera {
        let center = (bounds.min + bounds.max) * 0.5
        let radius = simd_length(bounds.max - bounds.min) * 0.5
        let fitDistance = radius / sinf(fovYRadians * 0.5) * 1.1
        // 64 units ~ 0.9 m (docs/skyrim/world/coordinates.md scale) — clears the
        // 10-unit near plane with room to spare.
        let distance = max(distance ?? fitDistance, 64)
        return SceneCamera(
            eye: center + simd_normalize(direction) * distance,
            target: center,
            sunDirection: defaultSunDirection,
            sunColor: defaultSunColor,
            ambientColor: defaultAmbientColor
        )
    }

    /// The camera yaw, counter-clockwise from +x, of a record's heading, which counts
    /// clockwise from +y.
    public static func yaw(ofRecordHeading heading: Float) -> Float {
        .pi / 2 - heading
    }

    /// The pose of an arrival at a record's placement, such as `XTEL`. The upright view
    /// ignores the y roll.
    public static func teleport(placement: PlacedReference.Placement) -> SceneCamera {
        teleport(
            to: placement.position, yaw: yaw(ofRecordHeading: placement.rotation.z),
            pitch: placement.rotation.x
        )
    }

    /// A pose with the feet at `position`. `yaw` counts counter-clockwise from +x.
    public static func teleport(
        to position: SIMD3<Float>, yaw: Float, pitch: Float = 0
    ) -> SceneCamera {
        let cosPitch = cosf(pitch)
        let forward = SIMD3<Float>(
            cosPitch * cosf(yaw),
            cosPitch * sinf(yaw),
            sinf(pitch)
        )
        return SceneCamera(
            eye: position,
            target: position + forward,
            sunDirection: defaultSunDirection,
            sunColor: defaultSunColor,
            ambientColor: defaultAmbientColor,
            walkFeetPosition: position
        )
    }
}
