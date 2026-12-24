// The paraboloid shadow views of a hemisphere or omni light: one half of all directions in a
// disc. The shaders repeat the mapping
// (docs/skyrim/rendering/shadows.md#the-paraboloid-map).

import OpenSkyFormatsCore
public import simd

/// A light's local axes in the world: forward is its +X, up its +Y.
nonisolated public struct PointShadowAxes: Equatable, Sendable {
    public let forward: SIMD3<Float>
    public let up: SIMD3<Float>

    /// The axes of a light with no rotation.
    public static let world = PointShadowAxes(forward: SIMD3(1, 0, 0), up: SIMD3(0, 1, 0))

    public init(forward: SIMD3<Float>, up: SIMD3<Float>) {
        self.forward = forward
        self.up = up
    }

    /// The axes of a light placed with the reference `rotation`, in radians.
    public init(rotation: SIMD3<Float>) {
        let turn = MatrixMath.placement(position: .zero, rotation: rotation, scale: 1)
        let forward = turn * SIMD4<Float>(1, 0, 0, 0)
        let up = turn * SIMD4<Float>(0, 1, 0, 0)
        guard simd_length_squared(forward).isFinite, simd_length_squared(up).isFinite else {
            self = .world
            return
        }
        self.init(
            forward: simd_normalize(SIMD3(forward.x, forward.y, forward.z)),
            up: simd_normalize(SIMD3(up.x, up.y, up.z))
        )
    }

    /// The light's local +Z.
    public var right: SIMD3<Float> {
        simd_cross(forward, up)
    }

    /// The axes of a viewer who looks backwards: up stays up, and right turns to the left.
    public var backwards: PointShadowAxes {
        PointShadowAxes(forward: -forward, up: up)
    }
}

/// One paraboloid view and the part of the light's layer it draws into.
nonisolated public struct PointShadowParaboloid: Equatable, Sendable {
    /// The part of the square layer; texture rows go down.
    public enum Part: Equatable, Sendable {
        case whole, upperHalf, lowerHalf
    }

    public let axes: PointShadowAxes
    public let part: Part

    public init(axes: PointShadowAxes, part: Part) {
        self.axes = axes
        self.part = part
    }

    /// World space to shares of the radius along right, up, and forward. The view reaches the
    /// clip box of this matrix, so it also culls.
    public func shares(light: SIMD3<Float>, radius: Float) -> float4x4 {
        let scale = 1 / max(radius.isFinite ? radius : 0, PointShadowShape.smallestFar)
        func row(_ axis: SIMD3<Float>) -> SIMD4<Float> {
            SIMD4(axis, -simd_dot(axis, light)) * scale
        }
        return float4x4(rows: [
            row(axes.right), row(axes.up), row(axes.forward), SIMD4(0, 0, 0, 1)
        ])
    }

    /// The place on the map, -1 to 1 on the front half, and the depth of a point given as
    /// shares of the radius.
    public static func mapped(_ share: SIMD3<Float>) -> SIMD3<Float> {
        let depth = simd_length(share)
        let below = max(depth + share.z, smallestDivisor)
        return SIMD3(share.x / below, share.y / below, depth)
    }

    /// Keeps a point straight behind the light finite.
    static let smallestDivisor: Float = 1e-6

    /// The first row and the row count of the part, in a layer of `side` texels.
    public func rows(side: Int) -> Range<Int> {
        switch part {
        case .whole: 0 ..< side
        case .upperHalf: 0 ..< side / 2
        case .lowerHalf: side / 2 ..< side
        }
    }

    /// The texture coordinate in the layer of a place on the map.
    public func texcoord(_ place: SIMD2<Float>) -> SIMD2<Float> {
        let whole = place * SIMD2(0.5, -0.5) + 0.5
        return switch part {
        case .whole: whole
        case .upperHalf: SIMD2(whole.x, whole.y / 2)
        case .lowerHalf: SIMD2(whole.x, 0.5 + whole.y / 2)
        }
    }
}

nonisolated extension PointShadowShape {
    /// The paraboloid views the light draws: one for a hemisphere, two for an omni light.
    public var paraboloids: [PointShadowParaboloid] {
        switch self {
        case .spot:
            []
        case let .hemisphere(axes):
            [PointShadowParaboloid(axes: axes, part: .whole)]
        case let .omni(axes):
            [
                PointShadowParaboloid(axes: axes, part: .upperHalf),
                PointShadowParaboloid(axes: axes.backwards, part: .lowerHalf)
            ]
        }
    }
}
