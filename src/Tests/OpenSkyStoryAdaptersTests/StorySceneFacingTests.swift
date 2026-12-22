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
    private let state = StoryPartState()
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let listener = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    private var adapter: StorySceneFacingAdapter {
        StorySceneFacingAdapter(game: host, state: state)
    }

    init() {
        host.fakeStoryManager.social.headTrackReachResult = 400
        host.fakeStreamer.actors.turnActorResult = 1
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

    private func frame(_ commands: [SceneCommand] = [], seconds: Float = 0.125) {
        state.advanceSceneTime(by: seconds)
        #expect(adapter.runTurning { commands } == commands)
    }

    private var turns: Int {
        host.fakeStreamer.actors.turnActorCalls.count
    }

    private var releases: [ReferenceKey] {
        host.fakeStreamer.actors.releaseActorFacingCalls
    }

    private func seat(_ sitState: FurnitureUse.SitState?) {
        var uses: [ReferenceKey: FurnitureUse] = [:]
        uses[Self.speaker] = sitState.map {
            FurnitureUse(sitState: $0, animationType: 1, entry: 0x10000, furniture: nil)
        }
        host.fakeIdles.furnitureResolutionValue = FurnitureConditionResolution(
            uses: uses, isAvailable: true
        )
    }

    /// The body turns from when the listener is out of reach until it is within 5 degrees.
    @Test func theBodyTurnsWhileTheLinePlays() throws {
        frame([line()])
        #expect(turns == 0, "the head reaches the listener")
        let asked = try #require(host.fakeHeadTracking.isLookOutOfRangeCalls.first)
        #expect(abs(asked.angle - 120 * .pi / 180) < 0.001)
        #expect(!asked.before)
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        frame()
        #expect(turns == 1)
        #expect(host.fakeStreamer.actors.turnActorCalls[0].heading == 0)
        host.fakeHeadTracking.isLookOutOfRangeResult = false
        frame()
        #expect(turns == 2, "a turn goes on once the head reaches the listener again")
        #expect(host.fakeHeadTracking.isLookOutOfRangeCalls.last?.before == true)
        host.fakeStreamer.actors.turnActorResult = 0.05
        frame()
        frame()
        #expect(turns == 3, "within 5 degrees the turn ends")
        #expect(releases.isEmpty)
    }

    @Test func theTurnEndsWithTheLine() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        frame([line()])
        #expect(turns == 1)
        frame(seconds: 3)
        #expect(releases == [Self.speaker])
        #expect(state.lineFacings.isEmpty)
        frame()
        #expect(turns == 1)
    }

    /// The next line of the speaker takes the place of the old turn.
    @Test func onlyALineWithTheFlagAndAListenerTurnsTheBody() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        frame([line(turns: false)])
        frame([line(lookAt: nil)])
        frame([line(lookAt: Self.speaker)])
        #expect(turns == 0)
        frame([line()])
        #expect(turns == 1)
        frame([line(turns: false)])
        #expect(turns == 1)
        #expect(releases == [Self.speaker])
    }

    @Test func aSeatAWalkOrADistantListenerKeepsTheBodyStill() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        frame([line()])
        #expect(turns == 1)
        seat(.sitting)
        frame()
        #expect(releases == [Self.speaker])
        seat(nil)
        host.fakeStreamer.actors.isActorWalkingResult = true
        frame()
        host.fakeStreamer.actors.isActorWalkingResult = false
        host.fakeStoryManager.social.headTrackReachResult = -1
        frame()
        #expect(turns == 1)
        host.fakeStoryManager.social.headTrackReachResult = 400
        frame()
        #expect(turns == 2, "the turn starts again while the line plays")
    }

    /// A fight and the player's dialogue turn the body themselves, so nothing lets it go.
    @Test func aFightOrTheDialogueMenuTakesTheBodyOver() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        frame([line()])
        host.fakeActorWorld.isInCombatResult = true
        frame()
        host.fakeActorWorld.isInCombatResult = false
        frame()
        #expect(turns == 2)
        host.fakeDialogueMenu.isOpen = true
        host.fakeDialogueMenu.speakerOrTarget = Self.speaker
        frame()
        #expect(turns == 2)
        #expect(releases.isEmpty)
    }

    /// Between NPCs no line waits, whatever way the speaker faces.
    @Test func onlyASpeakerThatTalksWithThePlayerWaits() {
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker))
        #expect(turns == 0)
        host.fakeHeadTracking.talksWithPlayerResult = true
        #expect(adapter.sceneSpeakerFacesPlayer(.player))
        #expect(!adapter.sceneSpeakerFacesPlayer(Self.speaker))
        #expect(turns == 1, "the body turns to the player meanwhile")
        frame()
        #expect(releases == [Self.speaker], "a stopped scene lets go")
    }

    @Test func aHeadThatFacesOrReachesThePlayerDoesNotWait() {
        host.fakeHeadTracking.talksWithPlayerResult = true
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker), "the head reaches the player")
        host.fakeHeadTracking.isLookOutOfRangeResult = true
        #expect(!adapter.sceneSpeakerFacesPlayer(Self.speaker))
        host.fakeHeadTracking.headTurnResult = 110 * .pi / 180
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker), "the turned head is 10 off")
        host.fakeHeadTracking.headTurnResult = 0
        host.fakeStreamer.actors.turnActorResult = nil
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker), "there is no body to turn")
        host.fakeStreamer.actors.turnActorResult = 1
        seat(.sitting)
        #expect(adapter.sceneSpeakerFacesPlayer(Self.speaker), "a seated body does not turn")
    }
}
