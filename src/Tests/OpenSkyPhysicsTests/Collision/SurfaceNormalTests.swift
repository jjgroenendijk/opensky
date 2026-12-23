// Which way a placed shape's surface faces, and how an ash pile lies on it.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct SurfaceNormalTests {
    private static func placed(_ geometry: NIFCollisionGeometry, at centre: SIMD3<Float>)
        throws -> StaticCollisionShape
    {
        try #require(StaticCollisionShape.placed(
            reference: FormID(5), transform: MatrixMath.translation(centre), geometry: geometry,
            layer: 2
        ).first)
    }

    @Test func anAshPileLiesOnFiveLayers() {
        var shape = DynamicBodyScene.wall(at: 10)
        #expect(shape.holdsAshPiles)
        let ground = (UInt8(0) ... 47).filter { layer in
            shape.layer = layer
            return shape.holdsAshPiles
        }
        #expect(ground == [1, 11, 13, 17, 27])
    }

    /// The normal points back at the side a ray comes from, also on a scaled shape.
    @Test func eachShapeKnowsWhichWayItsSurfaceFaces() throws {
        let east = SIMD3<Float>(1, 0, 0)
        let box = try Self.placed(.box(halfExtents: SIMD3(5, 5, 5)), at: SIMD3(100, 0, 0))
        #expect(box.surfaceNormal(at: SIMD3(95, 1, 2), facing: east) == -east)
        #expect(box.surfaceNormal(at: SIMD3(105, 1, 2), facing: -east) == east)
        let ball = try Self.placed(.sphere(radius: 10), at: SIMD3(100, 20, 0))
        #expect(ball.surfaceNormal(at: SIMD3(100, 10, 0), facing: SIMD3(0, 1, 0))
            == SIMD3(0, -1, 0))
        let post = try Self.placed(
            .capsule(first: SIMD3(0, 0, -50), second: SIMD3(0, 0, 50), radius: 4),
            at: SIMD3(60, 0, 0)
        )
        #expect(post.surfaceNormal(at: SIMD3(56, 0, 20), facing: east) == -east)
        let wall = DynamicBodyScene.wall(at: 150)
        #expect(wall.surfaceNormal(at: SIMD3(150, 0, 0), facing: east) == -east)
        let flat = StaticCollisionShape(
            reference: FormID(5), transform: MatrixMath.scale(uniform: 0),
            geometry: .sphere(radius: 1), bounds: ModelBounds(min: .zero, max: .one)
        )
        #expect(flat.surfaceNormal(at: .zero, facing: east) == nil)
        #expect(ball.surfaceNormal(at: SIMD3(100, 20, 0), facing: east) == nil)
    }

    /// The up axis is the normal in all three cases; the forward axis tells them apart.
    @Test(arguments: [
        (SIMD3<Float>(1, 3, 6), SIMD3<Float>(-1, 0, 0)),
        (SIMD3<Float>(3, -1, 6), SIMD3<Float>(0, 1, 0)),
        (SIMD3<Float>(5, 4, 1), SIMD3<Float>(0, 0, -1))
    ])
    func anAshPileTurnsByTheSlope(slope: SIMD3<Float>, facing: SIMD3<Float>) {
        let normal = simd_normalize(slope)
        let turned = MatrixMath.placement(
            position: .zero, rotation: SurfaceHit(position: .zero, normal: normal).ashPileRotation,
            scale: 1
        )
        let up = SIMD3(turned.columns.2.x, turned.columns.2.y, turned.columns.2.z)
        #expect(simd_distance(up, normal) < 1e-4)
        let forward = SIMD3(turned.columns.1.x, turned.columns.1.y, turned.columns.1.z)
        let laid = simd_normalize(facing - normal * simd_dot(facing, normal))
        #expect(simd_distance(forward, laid) < 1e-4)
    }
}
