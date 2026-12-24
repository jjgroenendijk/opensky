// Where the 3D book stands in its own scene, the camera that draws it, how it glides in
// and out, and its two lights. See docs/skyrim/ui/books.md#placement-and-lights.

import OpenSkyFormatsCore
public import OpenSkyMenusInterface
public import OpenSkyRenderCore
public import OpenSkyRendering
public import simd

/// The book in the interface scene, which has its own coordinates, with the camera at the
/// origin looking along -Y with +Z up, so screen right is -X. Pure, so tests drive it.
nonisolated public enum BookModelPlacement {
    /// The view ray runs through this point of the screen, 0 to 1 with y down.
    static let screenPoint = SIMD2<Float>(0.5, 0.445)
    static let bookDistance: Float = 110
    static let noteDistance: Float = 90
    /// The display field of view setting, in degrees, which the book camera scales.
    static let fieldOfViewDegrees: Float = 80
    static let nearPlane: Float = 15
    static let farPlane: Float = 20480
    /// The lean on top of the model's own turn, in the scene frame.
    static let leanRadians: Float = 25 * .pi / 180
    /// Where the book starts and ends its glide when read from the world.
    static let startPoint = SIMD3<Float>(-23, -501, 60)
    /// Frames after the model is in before the opening glide starts.
    public static let openDelayFrames = 5
    public static let glideSeconds = 1.0
    /// The longest graph step one tick takes, so a stall does not skip the page flip.
    public static let longestStep = 0.1

    static let forward = SIMD3<Float>(0, -1, 0)
    static let right = SIMD3<Float>(-1, 0, 0)
    static let up = SIMD3<Float>(0, 0, 1)

    /// Where and how the book stands: a place, a turn, and a scale.
    public struct Pose: Equatable, Sendable {
        public var position: SIMD3<Float>
        public var rotation: simd_quatf
        public var scale: Float

        public init(position: SIMD3<Float>, rotation: simd_quatf, scale: Float) {
            self.position = position
            self.rotation = rotation
            self.scale = scale
        }

        /// The same pose moved back by `centring`, a point in model space, so that point
        /// lands on the pose's place.
        public func centred(on centring: SIMD3<Float>) -> Self {
            Self(
                position: position - simd_act(rotation, centring * scale),
                rotation: rotation, scale: scale
            )
        }

        public var matrix: float4x4 {
            MatrixMath.translation(position) * float4x4(rotation)
                * float4x4(diagonal: SIMD4(scale, scale, scale, 1))
        }
    }

    /// Half the view's width at distance 1. The height follows from the screen's shape.
    static var halfWidth: Float {
        0.75 * tan(fieldOfViewDegrees * .pi / 1200)
    }

    public static func camera(aspectRatio: Float) -> BookModelCamera {
        let halfHeight = halfWidth / aspectRatio
        let projection = MatrixMath.perspective(
            fovYRadians: 2 * atan(halfHeight), aspectRatio: aspectRatio,
            nearZ: nearPlane, farZ: farPlane
        )
        let view = MatrixMath.lookAt(eye: .zero, target: forward, up: up)
        return BookModelCamera(
            viewProjection: projection * view, eye: .zero, forward: forward, right: right, up: up
        )
    }

    /// The point on the ray through the screen point, the distance times the screen's
    /// width over its height away.
    static func target(isNote: Bool, aspectRatio: Float) -> SIMD3<Float> {
        let halfHeight = halfWidth / aspectRatio
        let ndc = SIMD2(screenPoint.x * 2 - 1, 1 - screenPoint.y * 2)
        let ray = simd_normalize(
            forward + right * ndc.x * halfWidth + up * ndc.y * halfHeight
        )
        return ray * (isNote ? noteDistance : bookDistance) * aspectRatio
    }

    /// The book's turn: the model's inventory marker turn, radians about X, Y, then Z,
    /// leaned back in the scene frame. A model without a marker has a fixed turn and no
    /// lean.
    static func rotation(inventoryTurn: SIMD3<Float>?) -> simd_quatf {
        guard let turn = inventoryTurn else {
            return simd_quatf(float3x3(rows: [[-1, 0, 0], [0, 0, 1], [0, 1, 0]]))
        }
        let marker = simd_quatf(angle: -turn.x, axis: SIMD3(1, 0, 0))
            * simd_quatf(angle: -turn.y, axis: SIMD3(0, 1, 0))
            * simd_quatf(angle: -turn.z, axis: SIMD3(0, 0, 1))
        return simd_quatf(angle: leanRadians, axis: SIMD3(1, 0, 0)) * marker
    }

    /// Where the book rests once it is open.
    public static func placed(
        isNote: Bool, inventoryTurn: SIMD3<Float>?, aspectRatio: Float
    ) -> Pose {
        Pose(
            position: target(isNote: isNote, aspectRatio: aspectRatio),
            rotation: rotation(inventoryTurn: inventoryTurn), scale: 1
        )
    }

    /// Where the glide starts and ends: at the fixed point for a book read in the world,
    /// else where the item preview stood.
    public static func pose(startingAt start: BookGlideStart) -> Pose {
        switch start {
        case let .placed(rotation, scale):
            let turn = MatrixMath.placement(position: .zero, rotation: rotation, scale: 1)
            return Pose(position: startPoint, rotation: simd_quatf(turn), scale: scale)
        case let .preview(origin, turn, scale):
            return Pose(position: origin, rotation: turn, scale: scale)
        }
    }

    /// The share of a 1 s glide, eased: 0.5 × (1 − cos(π t)).
    public static func ease(_ share: Float) -> Float {
        (1 - cos(.pi * min(1, max(0, share)))) / 2
    }

    /// A pose between two, at an eased share: a straight move, the shorter turn, and a
    /// straight scale.
    public static func blend(_ from: Pose, _ to: Pose, eased: Float) -> Pose {
        Pose(
            position: from.position + (to.position - from.position) * eased,
            rotation: simd_slerp(from.rotation, to.rotation, eased),
            scale: from.scale + (to.scale - from.scale) * eased
        )
    }

    /// The light every item in the interface scene gets.
    static let itemLight = light(at: SIMD3(100, -350, 100), dimmer: 1.75)

    /// The two lights, at fixed points of the interface scene.
    public static let lights = [itemLight, light(at: SIMD3(10, -75, 10), dimmer: 1)]

    private static func light(at position: SIMD3<Float>, dimmer: Float) -> RenderPointLight {
        RenderPointLight(
            position: position, radius: 400, color: SIMD3(0.98, 0.95, 0.83) * dimmer,
            falloffExponent: 1
        )
    }
}
