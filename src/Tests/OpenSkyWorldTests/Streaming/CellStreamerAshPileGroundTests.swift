// The ground a script's ash pile lies on: which layers hold it, and which way they face.

import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct CellStreamerAshPileGroundTests {
    private static func block(
        top: Float, layer: UInt8?, transform: float4x4 = matrix_identity_float4x4
    ) -> [StaticCollisionShape] {
        StaticCollisionShape.placed(
            reference: FormID(0x40),
            transform: MatrixMath.translation(SIMD3(0, 0, top)) * transform
                * MatrixMath.translation(SIMD3(0, 0, -5)),
            geometry: .box(halfExtents: SIMD3(100, 100, 5)), layer: layer
        )
    }

    private static func ground(
        _ shapes: [StaticCollisionShape], water: Float? = nil
    ) throws -> SurfaceHit? {
        let streamer = CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner())
        var scene = CellStreamerFixture.cellScene(
            location: .interior(FormID(0x10)),
            staticCollision: CellStreamerFixture.collisionSet(shapes: shapes)
        )
        if let water {
            scene.waterVolumes = try WaterVolumeSet(volumes: [#require(WaterVolume(
                transform: MatrixMath.translation(SIMD3(0, 0, water - 50)),
                halfExtents: SIMD3(100, 100, 50), surface: water, currents: []
            ))])
        }
        streamer.interiorScene = scene
        return streamer.collision.ashPileGround(from: SIMD3(0, 0, 32), to: SIMD3(0, 0, -256))
    }

    @Test(arguments: [UInt8(1), 13, 17, 27])
    func aPileLiesOnGroundBelowLooseThings(layer: UInt8) throws {
        let hit = try #require(try Self.ground(
            Self.block(top: -40, layer: layer) + Self.block(top: 0, layer: 4)
        ))
        #expect(simd_distance(hit.position, SIMD3(0, 0, -40)) < 0.01)
        #expect(simd_distance(hit.normal, SIMD3(0, 0, 1)) < 1e-4)
    }

    @Test func aSlopeGivesItsOwnNormal() throws {
        let turn = MatrixMath.rotationY(radians: 0.4)
        let hit = try #require(try Self.ground(Self.block(top: -40, layer: 1, transform: turn)))
        #expect(simd_distance(hit.position, SIMD3(0, 0, -40)) < 0.01)
        #expect(simd_distance(hit.normal, SIMD3(sinf(0.4), 0, cosf(0.4))) < 1e-3)
    }

    @Test func aPileLiesOnTheWaterAboveTheGround() throws {
        let hit = try Self.ground(Self.block(top: -40, layer: 1), water: -10)
        #expect(hit == SurfaceHit(position: SIMD3(0, 0, -10), normal: SIMD3(0, 0, 1)))
    }

    @Test func thereIsNoGroundOutOfReach() throws {
        #expect(try Self.ground(Self.block(top: -300, layer: 1)) == nil)
        let streamer = CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner())
        #expect(streamer.collision.ashPileGround(from: .one, to: .one) == nil)
    }
}
