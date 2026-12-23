// The body turn of a scene line's speaker, and the line that waits for the player.

import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct StorySceneFacingTests {
    private let host = StoryHost()
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let listener = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    private var adapter: StorySceneFacingAdapter {
        StorySceneFacingAdapter(game: host)
    }

    init() {
        host.fakeStoryManager.social.headTrackReachResult = 400
        setSpeaker(facing: 120)
    }

    /// Every head is at one place in the fake, so the line to the listener points along +Y,
    /// and the speaker's own heading makes the angle.
    private func setSpeaker(facing degrees: Float) {
        host.fakeDialogueWorld.headPositionResult = .zero
        host.poses[Self.speaker] = [HeadTrackingCore.headBone: matrix_identity_float4x4]
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            placement: PlacedReference.Placement(
                position: .zero, rotation: SIMD3(0, 0, degrees * .pi / 180)
            ),
            scale: 1
        )
    }

    private func line(turns: Bool = true, lookAt: ReferenceKey? = Self.listener) -> SceneCommand {
        var line = SceneLine(
            speaker: Self.speaker, topic: FormID(1), info: FormID(2), seconds: 2, lookAt: lookAt
        )
        line.facesTarget = turns
        return .speak(line)
    }

    private func frame(_ commands: [SceneCommand]) {
        #expect(adapter.runTurning { commands } == commands)
    }

    /// Head tracking turns the body; a line only says whether it may.
    @Test func eachLineSaysWhetherItsSpeakersBodyMayTurn() {
        frame([line(), line(turns: false)])
        #expect(host.fakeHeadTracking.setSceneFacingCalls.map(\.turns) == [true, false])
        #expect(host.fakeHeadTracking.setSceneFacingCalls.map(\.actor)
            == [Self.speaker, Self.speaker])
    }

    /// The speaker talks with the player, who is out of the head's reach and behind it.
    private func letItWait() {
        host.fakeHeadTracking.talksWithPlayerResult = true
        host.fakeHeadTracking.bodyMayTurnResult = true
        host.fakeHeadTracking.isLookOutOfRangeResult = true
    }

    @Test func aSpeakerThatTalksWithThePlayerWaitsUntilItsHeadReaches() {
        letItWait()
        #expect(!adapter.sceneSpeakerFacesPlayer(Self.speaker))
        host.fakeHeadTracking.isLookOutOfRangeResult = false
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker), "the head reaches the player")
    }

    /// Between NPCs no line waits, whatever way the speaker faces.
    @Test func onlyASpeakerThatTalksWithThePlayerWaits() {
        letItWait()
        host.fakeHeadTracking.talksWithPlayerResult = false
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker))
    }

    @Test func aBodyThatMayNotTurnDoesNotWait() {
        letItWait()
        host.fakeHeadTracking.bodyMayTurnResult = false
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker))
    }

    /// The head is measured as it is drawn: turned by 110 degrees it is 10 off.
    @Test func aDrawnHeadThatFacesThePlayerDoesNotWait() {
        letItWait()
        let turn = simd_quatf(angle: 110 * .pi / 180, axis: SIMD3(0, 0, 1))
        host.poses[Self.speaker] = [HeadTrackingCore.headBone: float4x4(turn)]
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker))
    }

    @Test func aPlayerPastTheTrackedDistanceIsNotWaitedFor() {
        letItWait()
        host.fakeStoryManager.social.headTrackReachResult = -1
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker))
    }
}
