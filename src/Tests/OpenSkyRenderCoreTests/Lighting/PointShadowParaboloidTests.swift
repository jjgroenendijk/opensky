// The paraboloid views of the hemisphere and omni lights
// (docs/skyrim/rendering/shadows.md#the-paraboloid-map).

import OpenSkyRenderCore
import simd
import Testing

struct PointShadowParaboloidTests {
    private static let light = SIMD3<Float>(100, -40, 250)
    private static let axes = PointShadowAxes.world

    /// The point at `front`, `up`, and `right` from the light, through the caster's matrix.
    private static func mapped(
        _ view: PointShadowParaboloid, front: Float, up: Float, right: Float
    ) -> SIMD3<Float> {
        let offset = axes.forward * front + axes.up * up + axes.right * right
        let share = view.shares(light: light, radius: 1000) * SIMD4(light + offset, 1)
        return PointShadowParaboloid.mapped(SIMD3(share.x, share.y, share.z))
    }

    private static func texcoord(_ view: PointShadowParaboloid, _ place: SIMD3<Float>)
        -> SIMD2<Float>
    {
        view.texcoord(SIMD2(place.x, place.y))
    }

    @Test func aHemisphereDrawsOneViewAndAnOmniLightTwo() {
        #expect(PointShadowShape.hemisphere(Self.axes).paraboloids == [
            PointShadowParaboloid(axes: Self.axes, part: .whole)
        ])
        #expect(PointShadowShape.omni(Self.axes).paraboloids == [
            PointShadowParaboloid(axes: Self.axes, part: .upperHalf),
            PointShadowParaboloid(axes: Self.axes.backwards, part: .lowerHalf)
        ])
        let spot = PointShadowSpot(
            forward: Self.axes.forward, halfAngle: 1, nearClip: 5, edgeExponent: 1
        )
        #expect(PointShadowShape.spot(spot).paraboloids.isEmpty)
    }

    /// Radius 1000 and a point at forward 300, right 300, up 100.
    @Test func aPointInFrontLandsWhereTheGamePutsIt() throws {
        let view = try #require(PointShadowShape.hemisphere(Self.axes).paraboloids.first)
        let place = Self.mapped(view, front: 300, up: 100, right: 300)
        #expect(simd_distance(place, SIMD3(0.408, 0.136, 0.436)) < 1e-3)
        #expect(simd_distance(Self.texcoord(view, place), SIMD2(0.704, 0.432)) < 1e-3)
        let upper = try #require(PointShadowShape.omni(Self.axes).paraboloids.first)
        #expect(simd_distance(Self.texcoord(upper, place), SIMD2(0.704, 0.216)) < 1e-3)
    }

    /// The same point behind an omni light: right is mirrored, up stays up.
    @Test func aPointBehindAnOmniLightLandsInTheLowerHalf() throws {
        let view = try #require(PointShadowShape.omni(Self.axes).paraboloids.last)
        let place = Self.mapped(view, front: -300, up: 100, right: 300)
        #expect(simd_distance(place, SIMD3(-0.408, 0.136, 0.436)) < 1e-3)
        #expect(simd_distance(Self.texcoord(view, place), SIMD2(0.296, 0.716)) < 1e-3)
    }

    /// The matrix culls too: its clip box holds the half sphere in front, and no more.
    @Test func theViewsBoxHoldsTheHalfSphereInFront() throws {
        let view = try #require(PointShadowShape.hemisphere(Self.axes).paraboloids.first)
        let frustum = Frustum(viewProjection: view.shares(light: Self.light, radius: 1000))
        func sees(_ offset: SIMD3<Float>) -> Bool {
            let centre = Self.light + offset
            return frustum.intersects(min: centre - 10, max: centre + 10)
        }
        #expect(sees(SIMD3(500, 0, 0)))
        #expect(sees(SIMD3(5, 900, 0)))
        #expect(!sees(SIMD3(-100, 0, 0)))
        #expect(!sees(SIMD3(1100, 0, 0)))
        #expect(!sees(SIMD3(5, 1100, 0)))
    }

    /// A point straight behind the view and a light without a radius stay finite.
    @Test func theDegeneratePointsStayFinite() {
        let behind = PointShadowParaboloid.mapped(SIMD3(0, 0, -1))
        #expect(behind == SIMD3(0, 0, 1))
        let view = PointShadowParaboloid(axes: Self.axes, part: .whole)
        #expect(view.shares(light: .zero, radius: .infinity).columns.0.z.isFinite)
        #expect(view.shares(light: .zero, radius: 0).columns.0.z.isFinite)
    }

    @Test func theTwoHalvesShareTheRowsOfOneLayer() {
        func rows(_ part: PointShadowParaboloid.Part) -> Range<Int> {
            PointShadowParaboloid(axes: Self.axes, part: part).rows(side: 2048)
        }
        #expect(rows(.whole) == 0 ..< 2048)
        #expect(rows(.upperHalf) == 0 ..< 1024)
        #expect(rows(.lowerHalf) == 1024 ..< 2048)
    }
}
