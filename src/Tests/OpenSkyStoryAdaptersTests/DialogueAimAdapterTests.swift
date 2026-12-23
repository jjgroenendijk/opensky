// The point a conversation's turn and look limits aim at: the look-at node, else the head
// node, else 0.9 of the speaker's height above its feet.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkySessionTesting
import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct DialogueAimAdapterTests {
    private static let speaker = ReferenceKey.plugin(name: "test.esm", objectID: 0x41)

    /// Without records or a pose, the skeleton bound's height places the point.
    @Test func aSpeakerWithoutANodeIsAimedAtByItsSkeletonHeight() throws {
        let host = StoryHost()
        let adapter = DialogueWorldAdapter(game: host, stage: nil)
        #expect(adapter.dialogueAimPoint(of: Self.speaker) == nil)
        let fields = ESMFixture.field("NAME", Data([0x40, 0, 0, 0]))
            + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x41, data: fields)
        ))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.speaker, formID: FormID(0x41), isPersistent: true, record: .actor(actor)
        )
        host.fakeStreamer.actors.skeletonHalfExtentsResult = SIMD3(20, 20, 60)
        let point = try #require(adapter.dialogueAimPoint(of: Self.speaker))
        #expect(abs(point.z - 108) < 1e-3)

        // The model is 120 units high, so 105 units of water over the feet are 87.5 %.
        let talk = TalkActivationEvent(speaker: Self.speaker)
        host.fakeStreamer.collision.sampleWaterHeightResult = 105
        adapter.handleTalkActivation(talk)
        #expect(host.fakeDialogueMenu.beginCalls.isEmpty)
        host.fakeStreamer.collision.sampleWaterHeightResult = 104
        adapter.handleTalkActivation(talk)
        #expect(host.fakeDialogueMenu.beginCalls == [Self.speaker])
    }
}
