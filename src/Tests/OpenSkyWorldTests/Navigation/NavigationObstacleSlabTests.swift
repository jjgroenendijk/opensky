// The obstacle slab: which pieces count as obstacles, how the cut frame turns, and when a
// moving piece is cut again. See docs/skyrim/formats/navmesh.md#obstacle-references.

import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyNavigation
import OpenSkyPhysics
import simd
import Testing

struct NavigationObstacleSlabTests {
    /// The game's size test, with its odd last step: 60 tall, 10 along x, and 40 along y
    /// is dropped, while 10 along y is kept.
    @Test func theObstacleSizeTestFollowsTheGame() {
        #expect(NavigationDoorSlab.isObstacle(size: SIMD3(1, 1, 96)))
        #expect(!NavigationDoorSlab.isObstacle(size: SIMD3(100, 100, 47)))
        #expect(NavigationDoorSlab.isObstacle(size: SIMD3(16, 40, 60)))
        #expect(!NavigationDoorSlab.isObstacle(size: SIMD3(10, 40, 60)))
        #expect(NavigationDoorSlab.isObstacle(size: SIMD3(10, 10, 60)))
    }

    /// Only the side of a cell border away from 0 is pushed, on each axis alone.
    @Test func aCornerJustPastACellBorderIsPushed() {
        let pushed = NavigationDoorSlab.pushedOffBorder(SIMD3(4100, 4090, 4100))
        #expect(pushed == SIMD3(4130, 4090, 4100))
        #expect(NavigationDoorSlab.pushedOffBorder(SIMD3(-4100, -4090, 0))
            == SIMD3(-4070, -4090, 0))
        #expect(NavigationDoorSlab.pushedOffBorder(SIMD3(14, -14, 0)) == SIMD3(44, 16, 0))
        #expect(NavigationDoorSlab.pushedOffBorder(SIMD3(15, 2048, 0)) == SIMD3(15, 2048, 0))
    }

    /// The push comes before the box is measured, and only outdoors.
    @Test func thePushedCornersMoveTheBoxOutdoors() throws {
        let piece = NavigationObstaclePiece(
            reference: FormID(0xB00),
            bounds: ModelBounds(min: SIMD3(-50, 5, 0), max: SIMD3(50, 105, 100)),
            transform: matrix_identity_float4x4
        )
        let indoors = try #require(NavigationDoorSlab(piece: piece, isExterior: false))
        let outdoors = try #require(NavigationDoorSlab(piece: piece, isExterior: true))
        #expect(indoors.center == SIMD3(0, 55, 50))
        #expect(outdoors.center == SIMD3(0, 70, 50))
    }

    /// The cut frame faces along the body axis after its most vertical one, laid flat.
    @Test func theCutFrameTurnsWithTheBodyAboutZOnly() {
        #expect(NavigationDoorSlab.facing(of: matrix_identity_float4x4) == SIMD3(1, 0, 0))
        let turned = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)))
        let facing = NavigationDoorSlab.facing(of: turned)
        #expect(simd_distance(facing, SIMD3(0, 1, 0)) < 1e-5)
    }

    /// A part is cut again after it moves more than 5 units or turns more than 5 degrees.
    @Test func aMovingPieceIsCutAgainPastFiveUnitsOrDegrees() {
        let piece = NavigationObstaclePiece(
            reference: FormID(0xB00),
            bounds: ModelBounds(min: .zero, max: SIMD3(1, 1, 1)),
            transform: matrix_identity_float4x4
        )
        var near = piece
        near.transform = MatrixMath.translation(SIMD3(4, 0, 0))
        #expect(!near.needsRecut(since: piece))
        var far = piece
        far.transform = MatrixMath.translation(SIMD3(6, 0, 0))
        #expect(far.needsRecut(since: piece))
        var turned = piece
        turned.transform = simd_float4x4(simd_quatf(angle: 6 * .pi / 180, axis: SIMD3(0, 0, 1)))
        #expect(turned.needsRecut(since: piece))
    }
}
