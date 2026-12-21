// The aim point rule: the look-at node, else the head node, else 0.9 of the speaker's
// height above its feet.

import OpenSkyPlayer
import simd
import Testing

struct DialogueAimPointTests {
    /// The look-at part comes first; a later part of a type replaces an earlier one, and an
    /// empty name or an untyped part is skipped.
    @Test func theLookAtNodeComesBeforeTheHeadNode() {
        let parts: [(type: UInt8?, node: String?)] = [
            (1, "Old Head"), (0, "Torso"), (1, "NPC Head [Head]"), (nil, "Loose"), (3, "")
        ]
        #expect(DialogueAimPoint.nodeNames(of: parts) == ["NPC Head [Head]"])
        #expect(DialogueAimPoint.nodeNames(of: [(1, "Head"), (3, "Eyes")]) == ["Eyes", "Head"])
    }

    @Test func theFirstNodeInThePoseWinsElseTheHeight() {
        let pose = ["Head": float4x4(columns: (
            SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(1, 2, 120, 1)
        ))]
        let lift = float4x4(columns: (
            SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(10, 0, 5, 1)
        ))
        let feet = SIMD3<Float>(10, 0, 5)
        let found = DialogueAimPoint.point(of: DialogueAimPoint.Speaker(
            nodes: ["Eyes", "Head"], pose: pose, feet: feet, actorToWorld: lift, height: 100
        ))
        #expect(found == SIMD3(11, 2, 125))
        let fallback = DialogueAimPoint.point(of: DialogueAimPoint.Speaker(
            nodes: ["Eyes"], pose: pose, feet: feet, actorToWorld: lift, height: 100
        ))
        #expect(fallback == SIMD3(10, 0, 95))
    }

    /// The skeleton bound wins over the base object's bounds; neither gives no height.
    @Test func theSkeletonBoundGivesTheHeightBeforeTheBaseBounds() {
        #expect(DialogueAimPoint.modelHeight(
            skeletonHalfExtents: SIMD3(20, 20, 60), bounds: (-10, 100)
        ) == 120)
        #expect(DialogueAimPoint.modelHeight(skeletonHalfExtents: nil, bounds: (-10, 100)) == 110)
        #expect(DialogueAimPoint.modelHeight(skeletonHalfExtents: nil, bounds: nil) == 0)
    }
}
