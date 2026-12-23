// Scene playback over `SceneFixture`: the frames of a phase, a line said by the alias
// actor, a timer that holds its phase, conditions that skip a phase, and stops by request
// and by quest.

import Foundation
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
@testable import OpenSkyDialogueInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyWorldState
import Testing

@MainActor
struct SceneRuntimeTests {
    private let speaker = DialogueRuntimeFixture.speakerKey

    private var spokenLine: SceneLine {
        var line = SceneLine(
            speaker: speaker,
            topic: FormID(DialogueRuntimeFixture.ordinaryTopic),
            info: FormID(DialogueRuntimeFixture.ordinaryInfo), seconds: 0
        )
        // The fixture scene is not interruptible, so its lines skip the voice range test.
        line.checksVoiceRange = false
        return line
    }

    /// A line that starts too far away has no length, but only an interruptible scene tests it.
    @Test func onlyAnInterruptibleSceneCutsALineOutOfVoiceRange() throws {
        func seconds(flags: UInt32) throws -> [Float] {
            let driver = try SceneDriver(SceneFixture.scene(flags: flags))
            driver.host.inVoiceRange = false
            try driver.start()
            return try driver.frames(4).joined().compactMap { step in
                if case let .line(line) = step { line.seconds } else { nil }
            }
        }
        #expect(try seconds(flags: 0) == [2])
        #expect(try seconds(flags: 0x10) == [0])
    }

    /// Frame 1 holds the actors, frame 2 tests the conditions, frame 4 starts the actions. A
    /// phase with one line of no length takes 6 frames.
    @Test func aPhaseTakesTheGamesFrames() throws {
        let driver = try SceneDriver(SceneFixture.scene())
        driver.host.lineSeconds = 0
        #expect(try driver.start() == [.began])
        #expect(driver.state()?.holdsActors == false)
        let frames = try driver.frames(8)
        #expect(frames[0].isEmpty)
        #expect(frames[1] == [.phaseStarted(0)])
        #expect(frames[2].isEmpty)
        #expect(frames[3] == [.actionStarted(0), .line(spokenLine)])
        #expect(frames[4] == [.actionCompleted(0)])
        #expect(frames[5] == [.phaseCompleted(0, byConditions: false)])
        #expect(frames[6].isEmpty)
        #expect(frames[7] == [.phaseStarted(1)])
    }

    /// The timer counts the frame it starts in. It is done one frame after its time is up,
    /// and the frame after that ends the phase. A skipped phase costs one frame.
    @Test func aTimerIsSeenAsDoneTwoFramesLater() throws {
        let driver = try SceneDriver(SceneFixture.scene())
        driver.host.lineSeconds = 0
        try driver.start()
        let before = try driver.run(until: .actionStarted(1))
        #expect(!before.contains(.actionCompleted(1)))
        let ticks = Int(Double(SceneFixture.timerSeconds) / SceneDriver.frame)
        // The start frame is the first of them.
        #expect(try driver.frames(ticks - 1).allSatisfy(\.isEmpty))
        let end = try driver.frames(6)
        #expect(end == [
            [.actionCompleted(1)], [.phaseCompleted(1, byConditions: false)], [],
            [.phaseSkipped(2)], [.ending(.finished)], [.ended(.finished)]
        ])
        #expect(driver.state() == nil)
        let dialogue = try driver.runtime().dialogue
        #expect(dialogue.saidState(of: FormID(DialogueRuntimeFixture.ordinaryInfo)).saidCount == 1)
    }

    /// A phase whose start conditions pass runs; one with no actions takes 4 frames.
    @Test func anEmptyPhaseTakesFourFrames() throws {
        let driver = try SceneDriver(SceneFixture.scene())
        driver.gate = 2
        try driver.start()
        _ = try driver.run(until: .phaseStarted(2))
        #expect(try driver.frames(5) == [
            [], [.phaseCompleted(2, byConditions: false)], [], [.ending(.finished)],
            [.ended(.finished)]
        ])
    }

    /// The state survives a store snapshot, and playback goes on from it.
    @Test func aPlayingSceneSurvivesARestore() throws {
        let scene = try SceneFixture.scene()
        let driver = SceneDriver(scene)
        try driver.start()
        _ = try driver.run(until: .actionStarted(1))
        let restored = SceneDriver(scene)
        restored.now = driver.now
        restored.store.restore(from: driver.store.snapshot())
        #expect(restored.state() == driver.state())
        #expect(try restored.run(until: .ended(.finished)).last == .ended(.finished))
    }

    /// The end fragment goes out at once, and the next frame stops the scene.
    @Test func stopEndsTheSceneInTwoSteps() throws {
        let driver = try SceneDriver(SceneFixture.scene(flags: 0x02))
        let id = driver.scenes[0].formID
        try driver.start()
        try driver.tick()
        #expect(try driver.steps(driver.runtime().stop(id)) == [.ending(.stopped)])
        #expect(try driver.runtime().isPlaying(id))
        #expect(try driver.runtime().stop(id).isEmpty)
        #expect(driver.host.stoppedQuests.isEmpty)
        #expect(try driver.frames(1) == [[.ended(.stopped)]])
        #expect(try !driver.runtime().isPlaying(id))
        #expect(driver.host.stoppedQuests == [FormID(DialogueRuntimeFixture.runningQuest)])
    }

    /// The coordinator passes the scenes it knows play, so a tick reads no other scene.
    @Test func aTickOfNamedScenesAdvancesOnlyThose() throws {
        let driver = try SceneDriver(SceneFixture.scene())
        try driver.start()
        #expect(try driver.runtime().tick(scenes: []).isEmpty)
        #expect(try driver.runtime().tick(scenes: [FormID(0xDEAD)]).isEmpty)
        #expect(driver.state()?.stage == .waiting)
        _ = try driver.runtime().tick(scenes: [driver.scenes[0].formID])
        #expect(driver.state()?.stage == .held)
    }

    @Test func aSceneEndsAtOnceWhenItsQuestStops() throws {
        let driver = try SceneDriver(SceneFixture.scene(flags: 0x02))
        try driver.start()
        try driver.tick()
        driver.questStopped = true
        #expect(try driver.frames(1) == [[.ended(.questStopped)]])
        #expect(driver.host.stoppedQuests.isEmpty)
    }

    @Test func aSceneNeedsItsQuestRunning() throws {
        let scene = try SceneFixture.scene(quest: DialogueRuntimeFixture.dormantQuest)
        let driver = SceneDriver(scene)
        #expect(throws: SceneError.questNotRunning(FormID(DialogueRuntimeFixture.dormantQuest))) {
            try driver.start()
        }
    }

    /// An empty actor alias counts as a dead actor: its action ends at its start, so the
    /// same frame ends the phase.
    @Test func anEmptyAliasCompletesItsActionAtOnce() throws {
        let driver = try SceneDriver(SceneFixture.scene())
        driver.filled = false
        try driver.start()
        #expect(try driver.frames(4)[3] == [
            .actionStarted(0), .emptyAlias(0), .actionCompleted(0),
            .phaseCompleted(0, byConditions: false)
        ])
    }

    @Test func aQuestStartBeginsFlaggedScenes() throws {
        let driver = try SceneDriver(SceneFixture.scene(flags: 0x01))
        let runtime = try driver.runtime()
        let events = runtime.questDidStart(FormID(DialogueRuntimeFixture.runningQuest))
        #expect(driver.steps(events) == [.began])
        #expect(runtime.isPlaying(driver.scenes[0].formID))
    }

    /// A tick that changes nothing writes nothing.
    @Test func aWaitingTickDoesNotWriteTheStore() throws {
        let driver = try SceneDriver(SceneFixture.scene())
        try driver.start()
        _ = try driver.run(until: .actionStarted(0))
        let sequence = driver.store.nextJournalSequence
        try driver.tick()
        #expect(driver.store.nextJournalSequence == sequence)
    }

    // MARK: - Package actions and line timing

    /// The actor runs the package until it is done. The next phase's action step hands the
    /// actor back.
    @Test func aPackageActionRunsUntilItsPackageIsDone() throws {
        let driver = try SceneDriver(SceneFixture.packageScene())
        try driver.start()
        let started = try driver.run(until: .packageStarted(0, actor: speaker))
        #expect(started.last == .packageStarted(0, actor: speaker))
        #expect(driver.host.running[speaker] == [FormID(SceneFixture.walkPackage)])
        #expect(try driver.frames(20).allSatisfy(\.isEmpty))

        driver.host.packageDone = true
        #expect(try driver.frames(2) == [
            [.packageDone(0), .actionCompleted(0)], [.phaseCompleted(0, byConditions: false)]
        ])
        #expect(driver.host.released.isEmpty)
        _ = try driver.run(until: .actionStarted(1))
        #expect(driver.host.released == [speaker])
    }

    /// A package done before its end phase keeps its actor until that phase ended.
    @Test func anEarlyDonePackageHoldsItsActorUntilItsEndPhase() throws {
        let driver = try SceneDriver(SceneFixture.packageScene(walkEndPhase: 1))
        driver.host.packageDone = true
        try driver.start()
        _ = try driver.run(until: .phaseCompleted(1, byConditions: false))
        #expect(driver.host.released.isEmpty)
        _ = try driver.run(until: .actionStarted(2))
        #expect(driver.host.released == [speaker])
    }

    @Test func aPackageActionEndsWhenItsActorIsDisabled() throws {
        let driver = try SceneDriver(SceneFixture.packageScene())
        try driver.start()
        _ = try driver.run(until: .actionStarted(0))
        try driver.tick()
        driver.host.statuses[speaker] = .disabled
        #expect(try driver.frames(1)[0].contains(.actionCompleted(0)))
    }

    @Test func aPackageActionOnAThingIsDoneAtItsStart() throws {
        let driver = try SceneDriver(SceneFixture.packageScene())
        driver.host.statuses[speaker] = .notAnActor
        try driver.start()
        let steps = try driver.run(until: .actionCompleted(0))
        #expect(steps.contains(.actorUnavailable(0)))
        #expect(driver.host.running.isEmpty)
    }

    /// A done action whose package something replaced runs again and holds its phase.
    @Test func aReplacedPackageStartsItsDoneActionAgain() throws {
        let driver = try SceneDriver(SceneFixture.packageScene(walkEndPhase: 1))
        driver.host.packageDone = true
        try driver.start()
        _ = try driver.run(until: .phaseStarted(1))
        driver.host.packageDone = false
        driver.host.wasReplaced = true
        _ = try driver.run(until: .packageStarted(0, actor: speaker))
        driver.host.wasReplaced = false
        #expect(try driver.frames(80).joined().contains(.phaseCompleted(1, byConditions: false))
            == false)
        driver.host.packageDone = true
        #expect(try driver.frames(2).joined().contains(.phaseCompleted(1, byConditions: false)))
    }

    /// The end of a scene hands the package actor back to its schedule.
    @Test func stoppingASceneReleasesItsPackageActor() throws {
        let driver = try SceneDriver(SceneFixture.packageScene())
        try driver.start()
        _ = try driver.run(until: .actionStarted(0))
        try driver.runtime().stop(driver.scenes[0].formID)
        try driver.tick()
        #expect(driver.host.released == [speaker])
    }

    /// A line waits for its voice file, then lasts as long as the file.
    @Test func linesLastTheirVoiceFile() throws {
        let driver = try SceneDriver(SceneFixture.packageScene())
        driver.host.packageDone = true
        driver.host.lineSeconds = nil
        try driver.start()
        _ = try driver.run(until: .voiceLoading(1))
        #expect(try driver.frames(20).allSatisfy(\.isEmpty))

        driver.host.lineSeconds = 1
        #expect(try lines(driver.frames(1)[0]) == [1])
        #expect(driver.pending.isEmpty)
        #expect(try driver.frames(15).allSatisfy(\.isEmpty))
        #expect(try driver.frames(1) == [[.actionCompleted(1)]])
    }

    /// A looping line repeats after its pause while the timer holds the phase, and stops
    /// when the phase ends.
    @Test func aLoopingLineRepeatsUntilItsPhaseEnds() throws {
        let driver = try SceneDriver(SceneFixture.loopScene())
        driver.host.lineSeconds = 3
        try driver.start()
        let steps = try driver.run(until: .ended(.finished))
        // 20 seconds of a 3 second line and a 2 second pause.
        #expect(lines(steps).count >= 4)
        #expect(steps.count { $0 == .phaseCompleted(0, byConditions: false) } == 1)
        #expect(steps.last == .ended(.finished))
    }

    /// The scene emotion is that of the last action in the list for the actor.
    @Test func theLastActionOfAnActorGivesTheSceneEmotion() throws {
        let driver = try SceneDriver(SceneFixture.emotionScene())
        try driver.start()
        #expect(try driver.runtime().sceneEmotions().isEmpty)
        try driver.tick()
        #expect(try driver.runtime().sceneEmotions() == [speaker: SceneEmotion(type: 5, value: 60)])
        let timer = try SceneDriver(SceneFixture.timerScene(
            0x4100, actors: [TimerSceneActor(alias: 0)]
        ))
        try timer.start()
        try timer.tick()
        #expect(try timer.runtime().sceneEmotions() == [speaker: SceneEmotion(type: 0, value: 0)])
    }

    private func lines(_ steps: [SceneStep]) -> [Float] {
        steps.compactMap {
            if case let .line(line) = $0 {
                line.seconds
            } else {
                nil
            }
        }
    }
}
