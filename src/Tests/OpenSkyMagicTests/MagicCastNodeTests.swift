// Where an NPC's spell starts, and how a race with `0x10000` aims along its node.

import OpenSkyMagic
import OpenSkyMagicInterface
import simd
import Testing

struct MagicCastNodeTests {
    private static func node(at position: SIMD3<Float>, forward: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.1 = SIMD4(forward, 0)
        matrix.columns.3 = SIMD4(position, 1)
        return matrix
    }

    @Test func withoutANodeTheShotStartsUpTheBody() {
        let launch = MagicCastNode.launch(
            bones: [:], aimsFromNode: true, feet: SIMD3(0, 0, 10), height: 100
        )
        #expect(launch.origin == SIMD3(0, 0, 80))
        #expect(launch.direction == nil)
    }

    @Test func theHandNodeStartsTheShotAndOnlyTheFlagAimsAlongIt() {
        let bones = [MagicCastNode.rightHand: Self.node(
            at: SIMD3(5, 6, 7),
            forward: SIMD3(0, 2, 0)
        )]
        let plain = MagicCastNode.launch(bones: bones, aimsFromNode: false, feet: .zero, height: 1)
        #expect(plain.origin == SIMD3(5, 6, 7))
        #expect(plain.direction == nil)
        let aimed = MagicCastNode.launch(bones: bones, aimsFromNode: true, feet: .zero, height: 1)
        #expect(aimed.direction == SIMD3(0, 1, 0))
    }

    @Test func aRaceThatAimsFromItsNodeUsesTheHeadFirst() {
        let bones = [
            MagicCastNode.rightHand: Self.node(at: SIMD3(5, 6, 7), forward: SIMD3(0, 1, 0)),
            MagicCastNode.head: Self.node(at: SIMD3(1, 2, 3), forward: SIMD3(1, 0, 0))
        ]
        let launch = MagicCastNode.launch(bones: bones, aimsFromNode: true, feet: .zero, height: 1)
        #expect(launch.origin == SIMD3(1, 2, 3))
        #expect(launch.direction == SIMD3(1, 0, 0))
    }

    @Test func aDualCastLeavesFromTheLeftHandAndAShoutFromTheHead() {
        #expect(MagicCastNode.name(hand: .right, isDualCast: false) == SpellHand.right.magicNode)
        #expect(MagicCastNode.name(hand: .right, isDualCast: true) == SpellHand.left.magicNode)
        #expect(MagicCastNode.name(hand: nil, isDualCast: false) == MagicCastNode.head)
    }
}
