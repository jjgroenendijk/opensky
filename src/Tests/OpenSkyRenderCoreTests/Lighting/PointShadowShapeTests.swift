// The kind of view a shadow light's angle picks, the spot cone, and the spot view's
// projection (docs/skyrim/rendering/shadows.md#point-light-shadows).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
import simd
import Testing

struct PointShadowShapeTests {
    private static let east = SIMD3<Float>(1, 0, 0)
    private static let axes = PointShadowAxes.world

    private static func shape(
        _ kind: PointShadowKind, fieldOfView: Float = 60, offset: Float = 0, falloff: Float = 1
    ) -> PointShadowShape {
        PointShadowShape(
            kind: kind, fieldOfView: fieldOfView, fieldOfViewOffset: offset, nearClip: 5,
            falloffExponent: falloff, axes: axes
        )
    }

    private static func spot(of shape: PointShadowShape) -> PointShadowSpot? {
        if case let .spot(spot) = shape {
            return spot
        }
        return nil
    }

    /// Below pi a spot, from pi to below 2 pi a hemisphere, from 2 pi an omni light.
    @Test func theAngleNotTheFlagPicksTheView() throws {
        let spot = try #require(Self.spot(of: Self.shape(.spot)))
        #expect(abs(spot.halfAngle - 30 * .pi / 180) < 1e-6)
        #expect(spot.nearClip == 5)
        #expect(Self.shape(.spot, offset: 120) == .hemisphere(Self.axes))
        #expect(Self.shape(.spot, offset: 300) == .omni(Self.axes))
        #expect(Self.shape(.hemisphere) == .hemisphere(Self.axes))
        #expect(Self.shape(.omni) == .omni(Self.axes))
    }

    /// A field of view of 0 reads as 90; the half angle stays between 1 and 160 degrees.
    @Test func aSpotsHalfAngleReadsZeroAs90AndIsClamped() {
        func half(_ fov: Float, offset: Float = 0) -> Float? {
            if case let .spot(spot) = Self.shape(.spot, fieldOfView: fov, offset: offset) {
                return spot.halfAngle * 180 / .pi
            }
            return nil
        }
        #expect(abs((half(0) ?? 0) - 45) < 1e-4)
        #expect(abs((half(1) ?? 0) - 1) < 1e-4)
        #expect(abs((half(179.9) ?? 0) - 89.95) < 1e-3)
    }

    /// The cone's edge is `1 - r^e`; outside the cone and behind the light nothing is lit.
    @Test func theSpotConeFadesToItsEdge() throws {
        let spot = try #require(Self.spot(of: Self.shape(.spot, fieldOfView: 90, falloff: 2)))
        #expect(spot.lit(at: SIMD3(100, 0, 0)) == 1)
        // tan 45 is 1, so 50 units across at 100 along is r = 0.5: 1 - 0.25.
        #expect(abs(spot.lit(at: SIMD3(100, 50, 0)) - 0.75) < 1e-5)
        #expect(spot.lit(at: SIMD3(100, 0, 101)) == 0)
        #expect(spot.lit(at: SIMD3(-100, 0, 0)) == 0)
        let flat = try #require(Self.spot(of: Self.shape(.spot, falloff: 0)))
        #expect(flat.edgeExponent == 1)
    }

    /// The spot view puts its axis at the centre, its cone edge at the view's edge, and its
    /// near and far planes at depth 0 and 1.
    @Test func theSpotViewMatchesTheCone() {
        let spot = PointShadowSpot(
            forward: Self.east, halfAngle: .pi / 4, nearClip: 5, edgeExponent: 1
        )
        let light = SIMD3<Float>(10, 20, 30)
        let matrix = spot.viewProjection(light: light, radius: 500)
        func clip(_ offset: SIMD3<Float>) -> SIMD3<Float> {
            let point = matrix * SIMD4(light + offset, 1)
            return SIMD3(point.x, point.y, point.z) / point.w
        }
        #expect(simd_length(clip(SIMD3(5, 0, 0)) - SIMD3(0, 0, 0)) < 1e-4)
        #expect(abs(clip(SIMD3(500, 0, 0)).z - 1) < 1e-4)
        let (right, up) = spot.axes
        #expect(abs(clip(SIMD3(100, 0, 0) + right * 100).x - 1) < 1e-4)
        #expect(abs(clip(SIMD3(100, 0, 0) + up * 100).y - 1) < 1e-4)
    }

    /// A light placed with a heading of 90 degrees faces south: Bethesda angles turn clockwise.
    @Test func theAxesAreTheReferencesLocalXAndY() {
        let turned = PointShadowAxes(transform: MatrixMath.placement(
            position: SIMD3(5, 6, 7), rotation: SIMD3(0, 0, .pi / 2), scale: 3
        ))
        #expect(simd_length(turned.forward - SIMD3(0, -1, 0)) < 1e-5)
        #expect(simd_length(turned.up - SIMD3(1, 0, 0)) < 1e-5)
        #expect(simd_length(turned.right - SIMD3(0, 0, 1)) < 1e-5)
        #expect(PointShadowAxes(transform: matrix_identity_float4x4) == Self.axes)
        #expect(PointShadowAxes(transform: float4x4()) == Self.axes)
    }

    /// A stored near clip of 0 still gives a view; the far plane stays past it.
    @Test func aZeroNearClipKeepsAUsableView() {
        #expect(PointShadowMath.spotNear(0) == PointShadowMath.smallestSpotNear)
        #expect(PointShadowMath.spotNear(12) == 12)
        #expect(PointShadowMath.farPlane(radius: 10, near: 30) > 30)
        #expect(PointShadowMath.farPlane(radius: 12, near: 5) == 12)
        #expect(abs(PointShadowMath.farPlane(radius: .nan, near: 5) - 5.1) < 1e-5)
    }
}
