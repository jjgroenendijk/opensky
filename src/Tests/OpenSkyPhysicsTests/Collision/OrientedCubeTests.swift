// A turned cube against each kind of placed collision geometry.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct OrientedCubeTests {
    /// Turned by 45 degrees, its corners reach 14.14 along X and Y, and its faces 10.
    private static let turned = OrientedCube(centre: .zero, halfEdge: 10, yaw: .pi / 4)
    private static let straight = OrientedCube(centre: .zero, halfEdge: 10, yaw: 0)

    private static func touches(
        _ cube: OrientedCube, _ geometry: NIFCollisionGeometry, at centre: SIMD3<Float>
    ) throws -> Bool {
        try cube.touches(#require(StaticCollisionShape.placed(
            reference: FormID(5), transform: MatrixMath.translation(centre), geometry: geometry,
            layer: 2
        ).first))
    }

    @Test func theBoundsHoldTheTurnedCorners() {
        let bounds = OrientedCube(centre: SIMD3(1, 2, 3), halfEdge: 10, yaw: .pi / 4).bounds
        #expect(simd_distance(bounds.max, SIMD3(15.142, 16.142, 13)) < 0.01)
        #expect(simd_distance(bounds.min, SIMD3(-13.142, -12.142, -7)) < 0.01)
    }

    @Test func theTurnDecidesWhichBoxItMeets() throws {
        let box = NIFCollisionGeometry.box(halfExtents: SIMD3(2, 2, 2))
        let beside = SIMD3<Float>(15, 0, 0)
        #expect(try Self.touches(Self.turned, box, at: beside))
        #expect(try !Self.touches(Self.straight, box, at: beside))
        let corner = SIMD3<Float>(11, 11, 0)
        #expect(try !Self.touches(Self.turned, box, at: corner))
        #expect(try Self.touches(Self.straight, box, at: corner))
    }

    @Test func aSolidThatHoldsTheCubeTouchesIt() throws {
        #expect(try Self.touches(
            Self.turned, .box(halfExtents: SIMD3(200, 200, 200)), at: SIMD3(20, 0, 0)
        ))
    }

    @Test func roundShapesTouchByTheirRadius() throws {
        let ball = NIFCollisionGeometry.sphere(radius: 5)
        #expect(try Self.touches(Self.straight, ball, at: SIMD3(14.9, 0, 0)))
        #expect(try !Self.touches(Self.straight, ball, at: SIMD3(15.1, 0, 0)))
        let post = NIFCollisionGeometry.capsule(
            first: SIMD3(0, 0, -100), second: SIMD3(0, 0, 100), radius: 5
        )
        #expect(try Self.touches(Self.straight, post, at: SIMD3(14.9, 0, 60)))
        #expect(try !Self.touches(Self.straight, post, at: SIMD3(15.1, 0, 60)))
    }

    @Test func aWallMeetsItOnlyWhereItsTrianglesAre() {
        #expect(Self.straight.touches(DynamicBodyScene.wall(at: 9)))
        #expect(!Self.straight.touches(DynamicBodyScene.wall(at: 11)))
        #expect(Self.turned.touches(DynamicBodyScene.wall(at: 11)))
    }
}
