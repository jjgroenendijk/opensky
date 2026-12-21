// The free-space test of a dropped item against the placed collision and the land.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct DropSpaceReadsTests {
    /// A box from -10 to 10 on each axis.
    private static let box = StaticCollisionShape(
        reference: FormID(2), transform: matrix_identity_float4x4,
        geometry: .box(halfExtents: SIMD3(repeating: 10)),
        bounds: ModelBounds(min: SIMD3(repeating: -10), max: SIMD3(repeating: 10))
    )

    @Test func aSphereIsClearOnlyWhenItTouchesNothing() {
        let collision = FakeCellStreamerCollisionPort()
        #expect(collision.isClear(.zero, radius: 5))
        collision.staticCollisionCandidatesResult = [Self.box]
        #expect(!collision.isClear(SIMD3(13, 0, 0), radius: 5))
        #expect(collision.isClear(SIMD3(20, 0, 0), radius: 5))
        #expect(collision.isClear(.zero, radius: 0))
        collision.staticCollisionCandidatesResult = []
        collision.terrainCollisionCandidatesResult = [Self.box]
        #expect(!collision.isClear(SIMD3(13, 0, 0), radius: 5))
    }
}
