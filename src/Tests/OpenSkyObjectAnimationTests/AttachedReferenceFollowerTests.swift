import OpenSkyWorldInterface
import simd
import Testing

struct AttachedReferenceFollowerTests {
    private static func translation(_ offset: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(offset, 1)
        return matrix
    }

    private static func turn(_ radians: Float) -> float4x4 {
        float4x4(simd_quatf(angle: radians, axis: SIMD3(0, 0, 1)))
    }

    private static let attachment = CellAttachedReference(
        child: 2, parent: 1, node: "REF_ATTACH_NODE",
        parentPlacement: translation(SIMD3(100, 0, 0))
    )

    /// The parent's animation is already part of the way through when the child attaches.
    @Test func aChildKeepsItsPlaceWhenItAttachesToATurnedNode() {
        var follower = AttachedReferenceFollower()
        let moves = follower.moves([Self.attachment]) { _, _ in Self.turn(1) }
        let placed = SIMD4<Float>(150, 0, 0, 1)
        let moved = (moves[2]?.delta ?? .init()) * placed
        #expect(simd_distance(moved, placed) < 0.001)
        #expect(moves[2]?.parent == 1)
    }

    @Test func aChildThatLeftAttachesAnew() {
        var follower = AttachedReferenceFollower()
        _ = follower.moves([Self.attachment]) { _, _ in matrix_identity_float4x4 }
        _ = follower.moves([]) { _, _ in Self.translation(SIMD3(0, 0, 9)) }
        let moves = follower.moves([Self.attachment]) { _, _ in
            Self.translation(SIMD3(0, 0, 9))
        }
        #expect(moves[2]?.delta == matrix_identity_float4x4)
    }

    @Test func aChildTurnsAboutTheParentsNode() {
        var follower = AttachedReferenceFollower()
        _ = follower.moves([Self.attachment]) { _, _ in matrix_identity_float4x4 }
        let moves = follower.moves([Self.attachment]) { parent, node in
            parent == 1 && node == "REF_ATTACH_NODE" ? Self.turn(.pi / 2) : nil
        }
        let delta = moves[2]?.delta ?? matrix_identity_float4x4
        // A child placed 50 units east of the parent swings to 50 units north of it.
        let placed = SIMD4<Float>(150, 0, 0, 1)
        let moved = delta * placed
        #expect(abs(moved.x - 100) < 0.001)
        #expect(abs(moved.y - 50) < 0.001)
    }

    @Test func aParentWithoutThePosedNodeLeavesItsChild() {
        var follower = AttachedReferenceFollower()
        let moves = follower.moves([Self.attachment]) { _, _ in nil }
        #expect(moves.isEmpty)
    }
}
