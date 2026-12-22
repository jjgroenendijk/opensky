// The free-space test of a dropped item against the placed collision and the land.

import OpenSkyCombatInterface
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
        let space = DropObstacles(collision: collision)
        #expect(space.isClear(.zero, radius: 5))
        collision.collisionCandidatesResult = [Self.box]
        #expect(!space.isClear(SIMD3(13, 0, 0), radius: 5))
        #expect(space.isClear(SIMD3(20, 0, 0), radius: 5))
        // The whole radius counts, but touching the box is not overlapping it.
        #expect(!space.isClear(SIMD3(14.95, 0, 0), radius: 5))
        #expect(space.isClear(SIMD3(15, 0, 0), radius: 5))
        #expect(space.isClear(.zero, radius: 0))
        collision.collisionCandidatesResult = []
        collision.terrainCollisionCandidatesResult = [Self.box]
        #expect(!space.isClear(SIMD3(13, 0, 0), radius: 5))
        collision.terrainCollisionCandidatesResult = []
        #expect(space.isClear(SIMD3(13, 0, 0), radius: 5))
        let actor = CombatActorObservation(
            key: .plugin(name: "test.esp", objectID: 1), feet: SIMD3(500, 0, 0)
        )
        let withBodies = DropObstacles(collision: collision, actors: [actor]) { _ in [Self.box] }
        #expect(!withBodies.isClear(SIMD3(13, 0, 0), radius: 5))
    }

    /// Clutter, weapons, projectiles, water, triggers, small debris, invisible walls, and
    /// dead bodies let a drop through; a static, a prop, a trap, and an unnamed layer do not.
    @Test(arguments: [
        (nil, false), (1, false), (10, false), (14, false), (20, false),
        (4, true), (5, true), (6, true), (11, true), (12, true), (19, true), (27, true), (32, true)
    ] as [(UInt8?, Bool)])
    func onlySomeLayersStopADrop(layer: UInt8?, isClear: Bool) {
        let collision = FakeCellStreamerCollisionPort()
        let space = DropObstacles(collision: collision)
        var shape = Self.box
        shape.layer = layer
        collision.collisionCandidatesResult = [shape]
        #expect(space.isClear(.zero, radius: 5) == isClear)
    }
}
