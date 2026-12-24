// How often one capsule move reads the world, and that the contacts it kept are the ones at
// its end.

import OpenSkyEngineTesting
import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

struct CapsuleMoveQueryTests {
    private static let collider = CapsuleWorldCollider(capsule: .standard)

    private static func move(
        by displacement: SIMD3<Float>, against shape: StaticCollisionShape
    ) -> (result: CapsuleMoveResult, queries: Int) {
        var queries = 0
        let query = DynamicBodyScene.query([shape])
        let result = collider.move(from: .zero, displacement: displacement) { bounds in
            queries += 1
            return query(bounds)
        }
        return (result, queries)
    }

    /// A floor the capsule rests on moves it nowhere, so its contacts still hold at the end.
    @Test func aMoveNothingTurnsReadsTheWorldOnce() {
        let floor = DynamicBodyScene.box(
            center: SIMD3(0, 0, -10), half: SIMD3(100, 100, 10)
        )
        let (result, queries) = Self.move(by: SIMD3(2, 0, 0), against: floor)
        #expect(queries == 1)
        #expect(result.position == SIMD3(2, 0, 0))
        let still = Self.collider.move(
            from: result.position, displacement: .zero, query: DynamicBodyScene.query([floor])
        )
        #expect(!result.contacts.isEmpty)
        #expect(result.contacts.map(\.depth) == still.contacts.map(\.depth))
        #expect(result.contacts.map(\.normal) == still.contacts.map(\.normal))
    }

    /// A wall pushes the capsule back, so the world is read again where it ends.
    @Test func aMoveAWallTurnsReadsTheWorldAgain() {
        let radius = PlayerCapsule.standard.radius
        let wall = DynamicBodyScene.box(
            center: SIMD3(radius + 11, 0, 60), half: SIMD3(10, 100, 60)
        )
        let (result, queries) = Self.move(by: SIMD3(4, 0, 0), against: wall)
        #expect(queries == 2)
        #expect(result.position.x < 1.1)
        #expect(!result.contacts.isEmpty)
    }
}
