// The audio coordinator's world reads and its behavior before audio is enabled.
// The engine is never started, so no audio device is touched.

import Foundation
@testable import OpenSkyActorPresentation
@testable import OpenSkyAudio
@testable import OpenSkyCells
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWeather
@testable import OpenSkyWorld
import simd
import Testing

@MainActor
private final class FakeAudioWorld: AudioWorld {
    var audioWorldData: (any AudioRecordsPort)?
    var audioFileSystem: (any GameFileSource)?
    var audioListenerPose: (position: SIMD3<Float>, yaw: Float) = (.zero, 0)
    var playerFootstepArmatures: [FormID]?
    var playerGait: LocomotionGait?
    var playerFeetPosition: SIMD3<Float>?
    var audioAnimationTime: Float = 0
    var lipVariables: [String] = []
    private(set) var lipValues: [[String: Float]] = []

    func lipSyncTarget() -> LipSyncPlayback? {
        nil
    }

    func lipSyncTarget(for _: ReferenceKey) -> LipSyncPlayback? {
        nil
    }

    func lipVariableNames(of _: ReferenceKey) -> [String] {
        lipVariables
    }

    func setLipVariables(_ values: [String: Float], of _: ReferenceKey) {
        lipValues.append(values)
    }

    func speakerHeadPosition(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    func isActorSpeaker(_: ReferenceKey) -> Bool {
        true
    }

    func speakerFeetPosition(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    func playerConditionsPass(_: [Condition]) -> Bool {
        true
    }

    func audioStarted(
        engine _: WorldAudioEngine,
        sounds _: WorldAudioSoundDirector,
        music _: WorldMusicDirector,
        footsteps _: WorldAudioFootstepDirector
    ) {}
}

@MainActor
struct AudioCoordinatorTests {
    /// The coordinator holds the world `weak`, so a test keeps it alive.
    private static func makeCoordinator() -> (AudioCoordinator, FakeAudioWorld) {
        let world = FakeAudioWorld()
        world.audioFileSystem = InMemoryFileSource(files: [
            "music\\b.xwm": Data(),
            "music\\a.xwm": Data(),
            "sound\\voice\\skyrim.esm\\femaleeventoned\\a.fuz": Data(),
            "sound\\voice\\skyrim.esm\\malenord\\b.fuz": Data()
        ])
        let audio = AudioCoordinator(world: world)
        return (audio, world)
    }

    /// A category's menu value waits for the engine; before it starts nothing changes.
    @Test
    func aCategoryMenuValueWaitsForTheEngine() {
        let (audio, world) = Self.makeCoordinator()
        defer { withExtendedLifetime(world) {} }
        audio.setCategoryMenuValue(0.5, categoryKey: "AudioCategoryMUS")
        #expect(audio.engine == nil)
        #expect(audio.audioMasterVolume == 1)
    }

    /// The build makes the engine and its directors, but does not start the engine.
    @Test
    func theEngineBuildMakesTheDirectorsWithoutStarting() {
        let (audio, world) = Self.makeCoordinator()
        defer { withExtendedLifetime(world) {} }
        AudioCoordinator.EngineBuild(owner: audio).build()
        #expect(audio.engine?.isEnabled == false)
        #expect(audio.soundDirector != nil)
        #expect(audio.musicDirector != nil)
        #expect(audio.footstepDirector != nil)
    }

    @Test
    func musicPickerReadsTheFileSystemOnce() async {
        let (audio, world) = Self.makeCoordinator()
        #expect(audio.selectableAudioFileNames.isEmpty, "the list builds off the main actor")
        await audio.musicListing?.value
        #expect(audio.selectableAudioFileNames == ["music\\a.xwm", "music\\b.xwm"])
        world.audioFileSystem = InMemoryFileSource()
        #expect(audio.selectableAudioFileNames == ["music\\a.xwm", "music\\b.xwm"])
    }

    @Test
    func voicePickerFollowsTheFilter() async {
        let (audio, world) = Self.makeCoordinator()
        defer { withExtendedLifetime(world) {} }
        #expect(audio.selectableVoiceFileNames.isEmpty, "the list builds off the main actor")
        await audio.voiceListing?.value
        #expect(audio.selectableVoiceFileNames == [
            "sound\\voice\\skyrim.esm\\femaleeventoned\\a.fuz"
        ])
        audio.voiceFileFilter = ""
        #expect(audio.voiceFileMatchCount == 2)
        audio.voiceFileFilter = "malenord"
        #expect(audio.selectableVoiceFileNames == ["sound\\voice\\skyrim.esm\\malenord\\b.fuz"])
    }

    @Test
    func triggerReadsTheListenerPose() {
        let (audio, world) = Self.makeCoordinator()
        world.audioListenerPose = (SIMD3(1, 2, 3), 0)
        #expect(simd_distance(audio.triggerPosition(), SIMD3(701, 2, 3)) < 1e-3)
    }

    @Test
    func playRefusesWithoutARunningEngine() {
        let (audio, _) = Self.makeCoordinator()
        #expect(audio.playAudioFile(named: "music\\a.xwm") == .engineNotRunning)
        #expect(audio.playVoiceFile(named: "x.fuz") == .engineNotRunning)
        #expect(audio.lastVoiceError == "audio engine is not running")
        #expect(audio.currentVoiceDescription == nil)
        #expect(audio.voicePlaybackDescription.isEmpty)
    }

    @Test
    func speechRefusesWithoutARunningEngine() {
        let (audio, _) = Self.makeCoordinator()
        let speaker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x1A694)
        var finished = false
        audio.speak(["a.fuz"], speaker: speaker) { _ in finished = true }
        #expect(!audio.isSpeaking(speaker))
        #expect(!finished)
        #expect(audio.lastSpeechError == "audio is off")
        #expect(audio.speechDescription
            == "Dialogue speech: nobody speaking\nSpeech failed: audio is off")
    }

    @Test
    func aSpeechQueueSaysItsFilesInOrder() {
        var queue = SpeechQueue(paths: ["a.fuz", "b.fuz"])
        #expect(queue.next() == "a.fuz")
        #expect(queue.position == 1)
        #expect(queue.next() == "b.fuz")
        #expect(queue.position == 2)
        #expect(queue.next() == nil)
        #expect(queue.current == nil)
    }

    @Test
    func controlsReadDefaultsBeforeAudioIsEnabled() {
        let (audio, world) = Self.makeCoordinator()
        world.playerGait = .walk
        world.playerFeetPosition = .zero
        #expect(!audio.audioEnabled)
        #expect(audio.audioMasterVolume == 1)
        #expect(audio.sfxEnabled && audio.musicEnabled && audio.footstepsEnabled)
        #expect(audio.currentMusicStateName == "unknown")
        #expect(audio.currentFootstepTags.isEmpty)
        #expect(audio.footstepCounts.routed == 0 && audio.footstepCounts.played == 0)
        #expect(audio.forceMusicType(named: "MUSExplore") == .audioNotEnabled)
        #expect(audio.forcePlayFootstep(tag: "FSTWalkLeft") == .audioNotEnabled)
    }

    @Test
    func lipSyncToggleIsKeptWithoutAPlayback() {
        let (audio, _) = Self.makeCoordinator()
        #expect(audio.lipSyncEnabled)
        audio.lipSyncEnabled = false
        #expect(!audio.lipSyncEnabled)
        #expect(audio.lipSyncSnapshot == .empty)
    }
}

extension AudioCoordinatorTests {
    /// A line playing for `played` seconds of audio, the lips started `audioDelay` before.
    private static func playingChannel(
        _ path: String, played: Double, audioDelay: Double, timerDue: Float? = nil
    ) -> SpeechChannel {
        var queue = SpeechQueue(paths: [path])
        _ = queue.next()
        var channel = SpeechChannel(queue: queue, options: .standard)
        let clock = VoicePlaybackClock()
        clock.publish(played)
        channel.playing = VoicePlayback(sourceID: 7, duration: 3, lipData: nil, clock: clock)
        channel.lipStart = 0
        channel.audioDelay = audioDelay
        channel.timerDue = timerDue
        return channel
    }

    @Test
    func theLipsFollowTheVoiceClockAndATimerEndsTheLine() {
        let (audio, world) = Self.makeCoordinator()
        let talker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x10)
        let timed = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x11)
        var finished = false
        audio.speech.channels[talker] = Self.playingChannel("a.fuz", played: 1, audioDelay: 0.2)
        audio.speech.channels[timed] = Self.playingChannel(
            "b.fuz", played: 0.5, audioDelay: 0, timerDue: 4
        )
        audio.speech.channels[timed]?.onEvent = { finished = $0 == .ended }
        world.audioAnimationTime = 5
        audio.drainSpeech()
        let readout = audio.speechReadout
        #expect(readout.lines.map(\.file) == ["a.fuz"])
        let line = readout.lines.first
        #expect(abs((line?.lipSeconds ?? 0) - 1.2) < 1e-5)
        #expect(abs(line?.lipDrift ?? 1) < 1e-5)
        #expect(line?.state == "playing")
        #expect(readout.ended.map(\.reason) == ["timer"])
        #expect(readout.ended.first?.playedSeconds == 0.5)
        #expect(finished)
    }

    @Test
    func aStoppedLineIsNotedAndASpeakerWithNoPlaceIsInRange() {
        let (audio, _) = Self.makeCoordinator()
        let talker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x12)
        audio.speech.channels[talker] = Self.playingChannel("c.fuz", played: 2, audioDelay: 0)
        #expect(audio.speechMoment(of: talker)?.file == 0)
        #expect(audio.speechMoment(of: talker)?.isTalking == true)
        var events: [SpokenLineEvent] = []
        audio.speech.channels[talker]?.onEvent = { events.append($0) }
        audio.stopSpeaking(talker)
        #expect(events == [.cut])
        #expect(audio.speechMoment(of: talker) == nil)
        #expect(audio.speechReadout.ended.map(\.reason) == ["stopped"])
        #expect(audio.speechReadout.ended.first?.audioLength == 3)
        #expect(audio.isInVoiceRange(talker, options: .standard))
    }
}

extension AudioCoordinatorTests {
    @Test
    func theVoiceWaitsForTheLipsAndTheDelayIsCapped() {
        #expect(AudioCoordinator.voiceDelay(speechDelay: 0.3, lead: nil) == 0.001)
        #expect(AudioCoordinator.voiceDelay(speechDelay: 0.3, lead: 0.2) == 0.5)
        #expect(AudioCoordinator.voiceDelay(speechDelay: 9, lead: 4) == 10)
    }

    @Test
    func aLineInThePlayersHeadHasNoPlace() {
        let (audio, world) = Self.makeCoordinator()
        defer { withExtendedLifetime(world) {} }
        let talker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x16)
        var options = SpokenLineOptions()
        options.checksRange = true
        #expect(audio.voicePosition(of: talker, options: options) == audio.triggerPosition())
        let inHead = options.inPlayersHead()
        #expect(inHead.isInPlayersHead && !inHead.lipSync && !inHead.checksRange)
        #expect(audio.voicePosition(of: talker, options: inHead) == nil)

        #expect(!audio.isSpeaking(talker))
        var loading = Self.playingChannel("g.fuz", played: 0, audioDelay: 0)
        loading.isWaiting = true
        audio.speech.channels[talker] = loading
        #expect(audio.isSpeaking(talker), "a line that loads counts")

        var finishes = 0
        audio.speech.channels[talker]?.onEvent = { _ in finishes += 1 }
        audio.speak(["h.fuz"], speaker: talker, options: inHead)
        #expect(audio.speechReadout.ended.map(\.reason) == ["overlapped"])
        #expect(finishes == 0, "the end fragment of the old line does not run")
    }

    /// With no engine the audio cannot start, so the line waits and nothing breaks.
    @Test
    func aDelayedVoiceStartsWhenDueAndATimerLetsItPlayOn() {
        let (audio, world) = Self.makeCoordinator()
        let due = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x13)
        let timed = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x14)
        var waiting = Self.playingChannel("d.fuz", played: 0, audioDelay: 0.5)
        waiting.playing = nil
        waiting.delayed = DelayedVoice(data: Data(), path: "d.fuz", due: 1)
        audio.speech.channels[due] = waiting
        var ending = waiting
        ending.timerDue = 1
        ending.delayed = DelayedVoice(data: Data(), path: "e.fuz", due: 9)
        audio.speech.channels[timed] = ending
        world.audioAnimationTime = 2
        audio.drainSpeech()
        #expect(audio.speech.channels[due]?.delayed == nil)
        #expect(audio.speech.channels[due]?.playing == nil)
        #expect(audio.speech.channels[timed] == nil)
        #expect(audio.speechReadout.ended.map(\.reason) == ["timer"])
    }

    @Test
    func noLipTrackStartsWithoutDataOrAFace() {
        let (audio, _) = Self.makeCoordinator()
        let talker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x15)
        #expect(audio.startLipSync(lipData: nil, path: "f.fuz", on: nil).driver == nil)
        #expect(audio.startLipSync(lipData: Data([1]), path: "f.fuz", on: nil).track == nil)
        audio.speech.channels[talker] = Self.playingChannel("f.fuz", played: 0, audioDelay: 0)
        #expect(audio.startSpeakerLipSync(talker, lipData: Data([1])) == nil)
        #expect(audio.speech.channels[talker]?.lip == nil)
    }
}

extension AudioCoordinatorTests {
    private static let dragon = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)

    /// Two frames of an 8-slot grid: slot 0 then slot 7. The audio waits one frame.
    private static var creatureLips: Data {
        LIPFixture.file(body: LIPFixture.body(
            frameCount: 2, firstFrame: -1, targetCount: 8, slotsPerFrame: 8,
            cells: [
                LIPFixture.Cell(frame: 0, slot: 0, value: 0.25),
                LIPFixture.Cell(frame: 1, slot: 7, value: 0.5)
            ]
        ))
    }

    private static let dragonSlots = [
        "LipBigAah", "LipDST", "LipEee", "LipFV", "LipK", "LipL", "LipR", "LipTh"
    ]

    /// Each slot sets the variable its race names, a row each thirtieth of a second, and
    /// every variable goes to 0 when the line ends.
    @Test
    func aCreaturesLipGridSetsItsGraphVariables() throws {
        let (audio, world) = Self.makeCoordinator()
        world.lipVariables = Self.dragonSlots
        var channel = Self.playingChannel("d.fuz", played: 0, audioDelay: 0)
        channel.playing = nil
        audio.speech.channels[Self.dragon] = channel
        let lead = try #require(audio.startSpeakerLipSync(
            Self.dragon, lipData: Self.creatureLips
        ))
        #expect(abs(lead - 1.0 / 30) < 1e-9)
        #expect(world.lipValues.last?.count == 8)
        #expect(world.lipValues.last?["LipBigAah"] == 0.25)
        #expect(world.lipValues.last?["LipTh"] == 0)

        world.audioAnimationTime = 0.05
        audio.drainSpeech()
        #expect(world.lipValues.last?["LipBigAah"] == 0)
        #expect(world.lipValues.last?["LipTh"] == 0.5)

        world.audioAnimationTime = 0.07
        audio.drainSpeech()
        #expect(world.lipValues.last?["LipTh"] == 0, "the grid has only two rows")

        audio.stopSpeaking(Self.dragon)
        #expect(world.lipValues.last == Dictionary(
            uniqueKeysWithValues: Self.dragonSlots.map { ($0, Float(0)) }
        ))
        let count = world.lipValues.count
        audio.drainSpeech()
        #expect(world.lipValues.count == count)
    }

    /// The mouth keeps its own clock, wherever the sound is.
    @Test
    func aCreaturesLipsDoNotFollowTheSound() {
        let (audio, world) = Self.makeCoordinator()
        world.lipVariables = Self.dragonSlots
        world.audioAnimationTime = 5
        audio.speech.channels[Self.dragon] = Self.playingChannel(
            "d.fuz", played: 2, audioDelay: 0
        )
        _ = audio.startSpeakerLipSync(Self.dragon, lipData: Self.creatureLips)
        world.audioAnimationTime = 5.05
        audio.drainSpeech()
        #expect(world.lipValues.last?["LipTh"] == 0.5)
    }

    /// Slots past the grid's row stay at 0.
    @Test
    func aVariableWithoutASlotStaysAtRest() throws {
        let names = Self.dragonSlots + ["LipExtra"]
        let lips = try #require(CreatureLipTrack(
            track: LIPFile(data: Self.creatureLips), variables: names, start: 0
        ))
        #expect(lips.values(at: 0.05)["LipTh"] == 0.5)
        #expect(lips.values(at: 0.05)["LipExtra"] == 0)
    }

    /// A race that names no targets sets nothing.
    @Test
    func onlyARaceWithTargetNamesSetsVariables() throws {
        let (audio, world) = Self.makeCoordinator()
        audio.speech.channels[Self.dragon] = Self.playingChannel(
            "d.fuz", played: 0, audioDelay: 0
        )
        let creature = try LIPFile(data: Self.creatureLips)
        #expect(!audio.startCreatureLips(Self.dragon, track: creature))
        #expect(world.lipValues.isEmpty)
    }
}

extension AudioCoordinatorTests {
    /// The body is often dressed before audio starts, and again at each equip change.
    @Test
    func thePlayersFootstepSetsFollowTheWornArmatures() {
        let (audio, world) = Self.makeCoordinator()
        defer { withExtendedLifetime(world) {} }
        world.audioWorldData = FootstepRecordsOnly(
            footstepStore: WorldAudioFootstepDirectorTests.makeFootstepStore()
        )
        world.playerFootstepArmatures = [FormID(0x900)]
        AudioCoordinator.EngineBuild(owner: audio).build()
        #expect(audio.footstepDirector?.footstepSetDescription == "BootSet")
        audio.updateFootstepSets(armatures: [FormID(0x900), FormID(0x903)])
        #expect(audio.footstepDirector?.footstepSetDescription == "BootSet, CuirassSet")
        audio.updateFootstepSets(armatures: [])
        #expect(
            audio.footstepDirector?.footstepSetDescription == FootstepStore.defaultSetEditorID
        )
    }
}

private struct FootstepRecordsOnly: AudioRecordsPort {
    var soundStore: SoundRecordStore?
    var footstepStore: FootstepStore?
    var musicStore: MusicRecordStore?
    var aspcStore: AcousticSpaceStore?
    var materialTypes: MaterialTypeIndex?
    var effectRecords: EffectRecordStore?
    var weatherSystem: WeatherSystem?
}
