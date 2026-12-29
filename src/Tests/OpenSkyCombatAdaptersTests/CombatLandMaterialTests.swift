// The material of a sweep that ends on the land (docs/skyrim/formats/land.md).

import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct CombatLandMaterialTests {
    private let host = CombatHost()
    private var motion: CombatMotionAdapter {
        CombatWorldAdapter(game: host).motion
    }

    /// The land takes the material under the hit point, not the one of the whole quad.
    @Test func aSweepThatEndsOnTheLandReadsTheMaterialThere() throws {
        let quad = FormID(0x51)
        let snow = FormID(0x52)
        host.fakeStreamer.collision.terrainCollisionCandidatesResult = [Self.wall(
            0, atX: 6, material: quad
        )]
        host.fakeStreamer.collision.sampleTerrainResult = TerrainGroundSample(
            height: 0, normal: SIMD3(0, 0, 1), material: snow, visibility: .shown
        )
        let query = ShapeSweepQuery.sphere(
            center: .zero, radius: 0.5, direction: SIMD3(1, 0, 0), maximumDistance: 10
        )
        #expect(try #require(motion.sweep(query, meeting: nil)).material == snow)

        host.fakeStreamer.collision.collisionCandidatesResult = [Self.wall(
            3, atX: 3, material: quad
        )]
        let solid = try #require(motion.sweep(query, meeting: nil))
        #expect(solid.reference == FormID(3))
        #expect(solid.material == quad)
    }

    private static func wall(_ id: UInt32, atX x: Float, material: FormID) -> StaticCollisionShape {
        StaticCollisionShape(
            reference: FormID(id), transform: MatrixMath.translation(SIMD3<Float>(x, 0, 0)),
            geometry: .box(halfExtents: SIMD3(0.5, 5, 5)),
            bounds: ModelBounds(
                min: SIMD3<Float>(x - 0.5, -5, -5),
                max: SIMD3<Float>(x + 0.5, 5, 5)
            ),
            material: material
        )
    }
}
