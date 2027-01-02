// Where a moving sphere first touches a placed shape, for each kind of geometry.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct SphereTouchTests {
    private static let line = RaySegment(
        origin: .zero, direction: SIMD3(1, 0, 0), maximumDistance: 200
    )

    private static func placed(_ geometry: NIFCollisionGeometry, at centre: SIMD3<Float>)
        throws -> StaticCollisionShape
    {
        try #require(StaticCollisionShape.placed(
            reference: FormID(5), transform: MatrixMath.translation(centre), geometry: geometry,
            layer: 2
        ).first)
    }

    /// The line passes 12 units beside the box, so the touch is its edge and not its face.
    @Test func theSphereTouchesTheNearEdgeOfABoxBesideTheLine() throws {
        let box = try Self.placed(.box(halfExtents: SIMD3(5, 5, 5)), at: SIMD3(100, 17, 0))
        let touch = try #require(box.firstTouch(ofSphere: 16, along: Self.line))
        #expect(simd_distance(touch, SIMD3(95, 12, 0)) < 0.1)
        #expect(box.firstTouch(ofSphere: 11, along: Self.line) == nil)
        #expect(box.layer == 2)
    }

    @Test func eachRoundShapeIsTouchedOnItsSurface() throws {
        let ball = try Self.placed(.sphere(radius: 10), at: SIMD3(100, 20, 0))
        let ballTouch = try #require(ball.firstTouch(ofSphere: 16, along: Self.line))
        #expect(abs(simd_distance(ballTouch, SIMD3(100, 20, 0)) - 10) < 0.05)
        let post = try Self.placed(
            .capsule(first: SIMD3(0, 0, -50), second: SIMD3(0, 0, 50), radius: 4),
            at: SIMD3(60, 0, 0)
        )
        let postTouch = try #require(post.firstTouch(ofSphere: 16, along: Self.line))
        #expect(simd_distance(postTouch, SIMD3(56, 0, 0)) < 0.05)
    }

    @Test func aTriangleBeyondTheReachIsNotTouched() throws {
        let wall = DynamicBodyScene.wall(at: 150)
        let touch = try #require(wall.firstTouch(ofSphere: 16, along: Self.line))
        #expect(simd_distance(touch, SIMD3(150, 0, 0)) < 0.05)
        let short = RaySegment(origin: .zero, direction: SIMD3(1, 0, 0), maximumDistance: 100)
        #expect(wall.firstTouch(ofSphere: 16, along: short) == nil)
    }

    @Test func aPointInsideASolidIsItsOwnNearestPoint() throws {
        let box = try Self.placed(.box(halfExtents: SIMD3(5, 5, 5)), at: .zero)
        #expect(box.closestPoint(to: SIMD3(1, 2, 3)) == SIMD3(1, 2, 3))
        let ball = try Self.placed(.sphere(radius: 5), at: .zero)
        #expect(ball.closestPoint(to: SIMD3(1, 0, 0)) == SIMD3(1, 0, 0))
    }

    @Test func onlyTheStaticTerrainGroundAndPortalLayersAreScenery() {
        var shape = DynamicBodyScene.wall(at: 10)
        #expect(!shape.isFixedScenery)
        let scenery = (UInt8(0) ... 47).filter { layer in
            shape.layer = layer
            return shape.isFixedScenery
        }
        #expect(scenery == [1, 13, 17, 18])
    }

    /// docs/skyrim/world/activation-pick.md#the-layers-it-meets
    @Test func thePickMeetsItsOwnListOfLayers() {
        let met = (UInt8(0) ... 54).filter { StaticCollisionShape.isPicked(layer: $0) }
        #expect(met == [1, 2, 3, 4, 5, 6, 8, 9, 10, 13, 14, 15, 17, 18, 19, 28, 30, 32, 33])
        #expect(StaticCollisionShape.isPicked(layer: nil))
    }

    @Test func aLooseBodysShapesCarryItsLayer() {
        let body = DynamicBody(
            key: .generated(3), reference: FormID(3), cell: .interior(FormID(0x10)),
            definition: DynamicBodyDefinition(
                volumes: [], mass: 1,
                colliderShapes: [DynamicBodyColliderShape(
                    transform: matrix_identity_float4x4, geometry: .sphere(radius: 2),
                    material: nil
                )],
                collisionLayer: 5
            ),
            originPosition: .zero, orientation: .identityRotation
        )
        #expect(body.placedShapes().map(\.layer) == [5])
    }
}
