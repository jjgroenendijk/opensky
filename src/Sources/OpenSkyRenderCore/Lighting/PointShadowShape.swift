// The kind of shadow view a shadow-casting light gets: its angle picks a spot, a hemisphere,
// or an omni light, all facing the light's local +X axis. See
// docs/skyrim/rendering/shadows.md#point-light-shadows.

import Foundation
import OpenSkyFormatsCore
public import simd

/// How a shadow light casts.
nonisolated public enum PointShadowShape: Equatable, Sendable {
    /// Every direction.
    case omni
    /// The half in front of `forward`; a receiver behind it is fully lit.
    case hemisphere(forward: SIMD3<Float>)
    /// One perspective view along `forward`; nothing outside the cone is lit.
    case spot(PointShadowSpot)

    /// A spotlight's view: square and symmetric along `forward`.
    public static let spotHalfAngleRange: ClosedRange<Float> = 1 ... 160
    /// The far plane of a spot view is the radius, at least this.
    public static let smallestFar: Float = 0.1

    /// The shape a `LIGH` of `kind` casts. `fieldOfView` and `fieldOfViewOffset` are in degrees;
    /// `forward` is the light's local +X axis in the world.
    public init(
        kind: PointShadowKind, fieldOfView: Float, fieldOfViewOffset: Float, nearClip: Float,
        falloffExponent: Float, forward: SIMD3<Float>
    ) {
        let spotDegrees = (fieldOfView == 0 ? 90 : fieldOfView) + fieldOfViewOffset
        let angle: Float = switch kind {
        case .spot: spotDegrees * .pi / 180
        case .hemisphere: .pi
        case .omni: 2 * .pi
        }
        guard angle.isFinite, angle < 2 * .pi else {
            self = .omni
            return
        }
        let axis = simd_length_squared(forward) > 1e-12 ? simd_normalize(forward) : SIMD3(1, 0, 0)
        guard angle < .pi else {
            self = .hemisphere(forward: axis)
            return
        }
        let half = min(
            max(spotDegrees / 2, Self.spotHalfAngleRange.lowerBound),
            Self.spotHalfAngleRange.upperBound
        )
        self = .spot(PointShadowSpot(
            forward: axis, halfAngle: half * .pi / 180, nearClip: nearClip,
            edgeExponent: falloffExponent == 0 ? 1 : falloffExponent
        ))
    }

    /// The local +X axis of a light placed with the reference `rotation`, in radians.
    public static func forward(rotation: SIMD3<Float>) -> SIMD3<Float> {
        let turned = MatrixMath.placement(position: .zero, rotation: rotation, scale: 1)
            * SIMD4<Float>(1, 0, 0, 0)
        return SIMD3(turned.x, turned.y, turned.z)
    }
}

/// The `LIGH` shadow type flag.
nonisolated public enum PointShadowKind: Equatable, Sendable {
    case spot, hemisphere, omni
}

nonisolated public struct PointShadowSpot: Equatable, Sendable {
    public let forward: SIMD3<Float>
    /// Radians, half the full cone.
    public let halfAngle: Float
    /// The near plane in world units, as the record stores it.
    public let nearClip: Float
    /// The power of the cone's soft edge; 1 is a straight fade.
    public let edgeExponent: Float

    public init(forward: SIMD3<Float>, halfAngle: Float, nearClip: Float, edgeExponent: Float) {
        self.forward = forward
        self.halfAngle = halfAngle
        self.nearClip = nearClip
        self.edgeExponent = edgeExponent
    }

    /// The right and up axes of the spot's view; the shader builds the same pair.
    public var axes: (right: SIMD3<Float>, up: SIMD3<Float>) {
        let worldUp = abs(forward.z) < 0.99 ? SIMD3<Float>(0, 0, 1) : SIMD3(0, 1, 0)
        let right = simd_normalize(simd_cross(forward, worldUp))
        return (right, simd_cross(right, forward))
    }

    /// The share of the light that reaches `offset` from the light, before the shadow test:
    /// `1 - r^e` inside the cone, 0 outside it and behind the light. `r` is the tangent off the
    /// axis over the tangent of the half angle.
    public func lit(at offset: SIMD3<Float>) -> Float {
        let along = simd_dot(offset, forward)
        guard along > 0 else { return 0 }
        let across = simd_length(offset - forward * along)
        let ratio = across / along / tan(halfAngle)
        guard ratio <= 1 else { return 0 }
        return 1 - pow(ratio, edgeExponent)
    }

    /// World to clip for the spot's view of a light of `radius`; depth runs 0 at the near
    /// plane to 1 at the far plane.
    public func viewProjection(light: SIMD3<Float>, radius: Float) -> float4x4 {
        let (right, up) = axes
        let view = float4x4(rows: [
            SIMD4(right, -simd_dot(right, light)),
            SIMD4(up, -simd_dot(up, light)),
            SIMD4(-forward, simd_dot(forward, light)),
            SIMD4(0, 0, 0, 1)
        ])
        let near = PointShadowMath.spotNear(nearClip)
        let farPlane = PointShadowMath.farPlane(radius: radius, near: near)
        let scale = 1 / tan(halfAngle)
        let projection = float4x4(rows: [
            SIMD4(scale, 0, 0, 0),
            SIMD4(0, scale, 0, 0),
            SIMD4(0, 0, farPlane / (near - farPlane), near * farPlane / (near - farPlane)),
            SIMD4(0, 0, -1, 0)
        ])
        return projection * view
    }
}
