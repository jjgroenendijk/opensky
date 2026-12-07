// The audio coordinator's world reads and its behavior before audio is enabled.
// The engine is never started, so no audio device is touched.

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyAudio
@testable import OpenSkyCells
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyWorld
import simd
import Testing

@MainActor
private final class FakeAudioWorld: AudioWorld {
    var audioWorldData: (any AudioRecordsPort)?
    var audioFileSystem: (any GameFileSource)?
    var audioListenerPose: (position: SIMD3<Float>, yaw: Float) = (.zero, 0)
    var playerFeetArmatures: [FormID]?
    var playerGait: LocomotionGait?
    var playerFeetPosition: SIMD3<Float>?
    var audioAnimationTime: Float = 0

    func lipSyncTarget() -> LipSyncPlayback? {
        nil
    }

    func lipSyncTarget(for _: ReferenceKey) -> LipSyncPlayback? {
        nil
    }

    func speakerHeadPosition(of _: ReferenceKey) -> SIMD3<Float>? {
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
        audio.speak(["a.fuz"], speaker: speaker) { finished = true }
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
