// When the scripts of a line outside the menu run
// (docs/skyrim/dialogue/response-scripts.md#outside-the-menu).

import Foundation
import OpenSkyActorsInterface
import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldState
import Testing

@MainActor
struct OutsideLinesTests {
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let info = FormID(0x91)

    private var lines = OutsideLines()

    private static func line(
        _ info: FormID = info, parts: [Float] = [0]
    ) -> OutsideLine {
        OutsideLine(info: info, speaker: speaker, voice: .player, parts: parts)
    }

    private static func run(
        _ phase: TopicInfoFragmentPhase, _ info: FormID = info
    ) -> OutsideLines.Run {
        OutsideLines.Run(phase: phase, info: info, voice: .player)
    }

    @Test mutating func eachPartBeginsAndTheLineEndsOnce() {
        let id = lines.start(Self.line(), overlaps: false).id
        #expect(lines.note(.partStarted, of: id, now: 0) == [Self.run(.begin)])
        #expect(lines.note(.partStarted, of: id, now: 1) == [Self.run(.begin)])
        #expect(lines.note(.ended, of: id, now: 2) == [Self.run(.end)])
        #expect(lines.note(.cut, of: id, now: 3).isEmpty)
        #expect(lines.lines.isEmpty)
    }

    @Test mutating func aCutEndsOnlyALineThatSounded() {
        let dropped = lines.start(Self.line(), overlaps: false).id
        #expect(lines.note(.cut, of: dropped, now: 0).isEmpty)
        let heard = lines.start(Self.line(), overlaps: false).id
        _ = lines.note(.partStarted, of: heard, now: 0)
        #expect(lines.note(.cut, of: heard, now: 0) == [Self.run(.end)])
    }

    /// With a long start delay the speech timer runs out before the sound starts.
    @Test mutating func aLineWhoseTimerEndsFirstRunsBothScripts() {
        let id = lines.start(Self.line(), overlaps: false).id
        #expect(lines.note(.ended, of: id, now: 1) == [Self.run(.begin), Self.run(.end)])
    }

    @Test(arguments: [true, false])
    mutating func anOverlappedLineLosesItsEndScript(overlaps: Bool) {
        let old = lines.start(Self.line(), overlaps: false).id
        _ = lines.note(.partStarted, of: old, now: 0)
        let next = lines.start(Self.line(FormID(0x92)), overlaps: overlaps)
        #expect(next.runs == (overlaps ? [] : [Self.run(.end)]))
        #expect(lines.lines.keys.sorted() == [next.id])
    }

    @Test mutating func aSilentLineRunsByTheLengthOfItsParts() {
        let id = lines.start(Self.line(parts: [2, 3]), overlaps: false).id
        #expect(lines.note(.failed, of: id, now: 10) == [Self.run(.begin)])
        #expect(lines.note(.failed, of: id, now: 10).isEmpty)
        #expect(lines.advance(to: 11).isEmpty)
        #expect(lines.advance(to: 12.5) == [Self.run(.begin)])
        #expect(lines.advance(to: 14.9).isEmpty)
        #expect(lines.advance(to: 15) == [Self.run(.end)])
    }

    @Test mutating func aLineWithoutALengthEndsInTheNextUpdate() {
        let id = lines.start(Self.line(), overlaps: false).id
        _ = lines.note(.failed, of: id, now: 10)
        #expect(lines.advance(to: 10).isEmpty)
        #expect(lines.advance(to: 10.01) == [Self.run(.end)])
    }
}

/// The adapter feeds the lines from the sound, the frames, and the state of the speaker.
@MainActor
struct OutsideLineScriptTests {
    private let host = StoryHost()
    private let adapter: StoryWorldAdapter
    private let runtime = FakeDialogueRuntimePort()
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let topic = FormID(0x92)
    private static let info = FormID(0x91)

    init() throws {
        adapter = StoryWorldAdapter(
            game: host, stage: nil, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        host.fakeDialogue.speechTimersValue = SpeechTimerSettings()
        host.fakeDialogueWorld.headPositionResult = .zero
        let records = DialogueFixture.topicRecord(
            formID: Self.topic.rawValue,
            fields: DialogueFixture.editorID("Greeting") + DialogueFixture.topicData()
        ) + DialogueFixture.topicChildren(
            parent: Self.topic.rawValue,
            infos: DialogueFixture.infoRecord(
                formID: Self.info.rawValue,
                fields: DialogueFixture.infoData() + DialogueFixture.response(number: 1)
                    + DialogueFixture.response(number: 2)
            )
        )
        runtime.dialogueValue = try DialogueStore(
            file: ESMFile(data: DialogueFixture.plugin(dialogueChildren: records)),
            pluginName: "Base.esm"
        )
        runtime.topicsLinkedSpeakerResult = DialogueSelection(
            offers: [DialogueTopicOffer(topic: Self.topic, info: Self.info, considered: [])],
            rejected: [], tally: ConditionTally()
        )
        runtime.topicsSubtypeSpeakerResult = runtime.topicsLinkedSpeakerResult
        host.fakeDialogue.runtime = runtime
    }

    private var phases: [TopicInfoFragmentPhase] {
        runtime.runScriptCalls.map(\.phase)
    }

    /// Nobody hears the line, so it is over in the next update.
    @Test func aSpeakerWithoutABodyRunsBothScripts() {
        host.fakeDialogueWorld.headPositionResult = nil
        #expect(adapter.sayTopic("TRES", speaker: Self.speaker, lookAt: nil) == 0)
        #expect(runtime.pickCalls.map(\.id) == [Self.info])
        #expect(phases == [.begin])
        adapter.frames.runScenes(delta: 0.1)
        adapter.sceneLines.advanceScripts()
        #expect(phases == [.begin, .end])
        #expect(runtime.runScriptCalls.map(\.speaker) == [Self.speaker, Self.speaker])
    }

    /// The text gives the time of each part of a line with no voice file.
    @Test func aLineWithoutAVoiceFileEndsAfterItsText() {
        host.fakeAudio.isInVoiceRangeResult = true
        let info = runtime.dialogue.info(Self.info)
        let parts = adapter.sceneLines.silentParts(of: info, seconds: 100)
        #expect(parts.count == 2)
        #expect(parts.reduce(0, +) == 100)
        adapter.sceneLines.startLine(
            info: Self.info, speaker: Self.speaker, lookAt: nil, seconds: 100
        )
        #expect(phases == [.begin])
        adapter.frames.runScenes(delta: 50)
        adapter.sceneLines.advanceScripts()
        #expect(phases == [.begin, .begin])
        adapter.frames.runScenes(delta: 51)
        adapter.sceneLines.advanceScripts()
        #expect(phases == [.begin, .begin, .end])
    }

    /// The voice tells when its parts start. The death of the speaker cuts it.
    @Test func theDeathOfTheSpeakerCutsItsLine() throws {
        host.fakeAudio.isSpeakingResult = true
        adapter.sceneLines.startLine(
            info: Self.info, speaker: Self.speaker, lookAt: nil, seconds: 3
        )
        #expect(phases.isEmpty)
        let id = try #require(adapter.state.outsideLines.lines.keys.first)
        adapter.sceneLines.note(.partStarted, of: id)
        adapter.sceneLines.advanceScripts()
        #expect(phases == [.begin])
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.speaker, feet: .zero, isDead: true
        )
        adapter.sceneLines.advanceScripts()
        #expect(host.fakeAudio.stopSpeakingCalls == [Self.speaker])
        #expect(phases == [.begin, .end])
    }

    @Test func theUnloadOfTheSpeakerCutsItsLine() {
        host.fakeAudio.isSpeakingResult = true
        adapter.sceneLines.startLine(
            info: Self.info, speaker: Self.speaker, lookAt: nil, seconds: 3
        )
        host.fakeDialogueWorld.headPositionResult = nil
        adapter.sceneLines.advanceScripts()
        #expect(host.fakeAudio.stopSpeakingCalls == [Self.speaker])
        #expect(phases.isEmpty, "its voice still loaded")
        #expect(adapter.state.outsideLines.lines.isEmpty)
    }

    /// Below the High level only the scripts of the line run, without the flag for a voice.
    @Test func aFarActorRunsItsScriptsAtOnce() throws {
        let say = adapter.frames.scriptedSay
        let info = try #require(runtime.dialogue.info(Self.info))
        say.deliver(
            info, by: Self.speaker, as: .player, kind: .awayActor(base: FormID(0x30)),
            inPlayersHead: false
        )
        #expect(phases == [.begin, .end])
        #expect(host.fakeAudio.speakCalls.isEmpty)
        #expect(say.say(
            topic: Self.topic, speaker: Self.speaker, speakAs: .player, inPlayersHead: false
        ))
        #expect(runtime.runScriptCalls.last?.speaker == .player, "a thing speaks as another")
    }

    /// A breath has no padding after its audio.
    @Test func theLineEndsOnItsSpeechTimer() throws {
        let info = try #require(runtime.dialogue.info(Self.info))
        let padding = host.fakeDialogue.speechTimers.padded(0)
        #expect(padding > 0)
        #expect(adapter.sceneLines.padding(of: info) == padding)
        adapter.sceneLines.startLine(
            info: Self.info, speaker: Self.speaker, lookAt: nil, seconds: 3
        )
        #expect(host.fakeAudio.speakCalls.map(\.options.timerPadding) == [Double(padding)])
    }
}
