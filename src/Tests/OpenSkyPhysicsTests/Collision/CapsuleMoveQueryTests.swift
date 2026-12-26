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

    /// A body whose core is inside a box leaves by the nearest side, also when it walks the
    /// other way, and a move beside the box is not touched by the rule.
    @Test func aBodyInsideABoxLeavesByTheNearestSide() {
        let box = DynamicBodyScene.box(center: SIMD3(30, 0, 60), half: SIMD3(40, 200, 300))
        let query = DynamicBodyScene.query([box])
        #expect(Self.collider.overlaps(at: .zero, query: query))
        var feet = SIMD3<Float>.zero
        for _ in 0 ..< 60 {
            feet = Self.collider.move(from: feet, displacement: SIMD3(1, 0, 0), query: query)
                .position
        }
        #expect(abs(feet.x + 10 + PlayerCapsule.standard.radius) < 0.1)
        #expect(!Self.collider.overlaps(at: feet, query: query))
        #expect(!Self.collider.overlaps(at: SIMD3(-200, 0, 0), query: query))
    }
}
