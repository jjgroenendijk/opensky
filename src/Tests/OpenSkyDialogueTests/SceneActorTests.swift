// Scene actors: one scene at a time per actor, `ForceStart()`, interruptible
// scenes, and the actor behaviour flags that pause or end a scene.

import Foundation
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
import OpenSkyDialogueInterface
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct SceneActorTests {
    private let speaker = DialogueRuntimeFixture.speakerKey

    private func timerScene(
        _ id: UInt32, sceneFlags: UInt32 = 0, actorFlags: UInt32 = 0, behavior: UInt32 = 0
    ) throws -> CatalogScene {
        try SceneFixture.timerScene(
            id, sceneFlags: sceneFlags, actors: [TimerSceneActor(
                alias: 0,
                flags: actorFlags,
                behavior: behavior
            )]
        )
    }

    private func steps(_ events: [SceneEvent], of scene: CatalogScene) -> [SceneStep] {
        events.filter { $0.scene == scene.formID }.map(\.step)
    }

    @Test func behaviorBitsDecode() throws {
        let scene = try timerScene(0x4100, actorFlags: 0x02, behavior: 26)
        let actor = try #require(scene.scene.actors.first)
        #expect(actor.isOptional)
        #expect(actor.behavior == [.deathEnd, .combatEnd, .dialoguePause])
    }

    /// `LNAM` 0x01 keeps the player from using the actor while the scene plays.
    @Test func aFlaggedActorBlocksActivationWhileItsScenePlays() throws {
        let blocking = try SceneDriver(timerScene(0x4100, actorFlags: 0x01))
        #expect(try !blocking.runtime().blocksActivation(of: speaker))
        try blocking.start()
        try blocking.tick()
        #expect(try blocking.runtime().blocksActivation(of: speaker))
        let open = try SceneDriver(timerScene(0x4101))
        try open.start()
        try open.tick()
        #expect(try !open.runtime().blocksActivation(of: speaker))
    }

    /// Marks both scenes as playing, the second one frame after the first took the actor.
    private func contest(
        _ first: CatalogScene, _ second: CatalogScene
    ) throws -> (driver: SceneDriver, events: [SceneEvent]) {
        let driver = SceneDriver(first, second)
        try driver.start(first)
        try driver.tick()
        try driver.start(second)
        return try (driver, driver.tick())
    }

    /// A second scene waits before its begin fragment while the first holds the actor.
    @Test func aSceneWaitsForAnActorInAnotherScene() throws {
        let first = try timerScene(0x4100)
        let second = try timerScene(0x4101)
        let (driver, events) = try contest(first, second)
        #expect(steps(events, of: second) == [.waitingForActors])
        #expect(try driver.steps(driver.tick(), of: second).isEmpty)

        _ = try driver.run(until: .ended(.finished))
        try driver.tick()
        #expect(driver.state(of: second)?.holdsActors == true)
    }

    /// An optional actor held elsewhere does not hold the scene back.
    @Test func anOptionalActorDoesNotWait() throws {
        let second = try timerScene(0x4101, actorFlags: 0x02)
        let (driver, _) = try contest(timerScene(0x4100), second)
        #expect(driver.state(of: second)?.stage == .held)
    }

    @Test func anInterruptibleSceneGivesWay() throws {
        let first = try timerScene(0x4100, sceneFlags: 0x10)
        let second = try timerScene(0x4101)
        let (driver, events) = try contest(first, second)
        #expect(steps(events, of: first) == [.ending(.interrupted)])
        #expect(driver.state(of: second)?.stage == .held)
        // The scene that ends comes last among the holders.
        #expect(try driver.runtime().scene(holding: speaker) == second.formID)
        #expect(try driver.steps(driver.tick(), of: first) == [.ended(.interrupted)])
    }

    /// `GetCurrentScene` names the scene that holds the actor, not one that waits for it.
    @Test func theCurrentSceneIsTheOneHoldingTheActor() throws {
        let first = try timerScene(0x4100)
        let (driver, _) = try contest(first, timerScene(0x4101))
        #expect(try driver.runtime().scene(holding: speaker) == first.formID)
        #expect(try driver.runtime().scene(holding: .player) == nil)
    }

    /// A forced start skips the wait, also while the other scene still ends.
    @Test func forceStartStopsScenesWithTheSameActors() throws {
        let first = try timerScene(0x4100)
        let second = try timerScene(0x4101)
        let driver = SceneDriver(first, second)
        try driver.start(first)
        try driver.tick()
        let events = try driver.runtime().forceStart(second.formID)
        #expect(steps(events, of: first) == [.ending(.interrupted)])
        #expect(steps(events, of: second) == [.began])
        try driver.tick()
        #expect(driver.state(of: first) == nil)
        #expect(driver.state(of: second)?.stage == .held)
    }

    /// docs/skyrim/dialogue/scenes.md: its actors are still in it, so it stops itself.
    @Test func forceStartOfAPlayingSceneEndsIt() throws {
        let scene = try timerScene(0x4100)
        let driver = SceneDriver(scene)
        try driver.start()
        _ = try driver.run(until: .actionStarted(0))
        #expect(try driver.runtime().forceStart(scene.formID)
            .map(\.step) == [.ending(.interrupted)])
        #expect(try driver.runtime().forceStart(scene.formID).isEmpty, "it ends already")
        #expect(try driver.tick().map(\.step) == [.ended(.interrupted)])
        #expect(driver.state(of: scene) == nil)
    }

    @Test func forceStartOfASceneThatWaitsSkipsTheWait() throws {
        let first = try timerScene(0x4100)
        let second = try timerScene(0x4101)
        let (driver, _) = try contest(first, second)
        #expect(driver.state(of: second)?.stage == .waiting)
        _ = try driver.runtime().forceStart(second.formID)
        #expect(driver.state(of: second)?.isForced == true)
    }

    private func playing(_ behavior: UInt32) throws -> SceneDriver {
        let driver = try SceneDriver(timerScene(0x4100, behavior: behavior))
        try driver.start()
        _ = try driver.run(until: .actionStarted(0))
        return driver
    }

    /// Death end stops a scene that starts with a dead actor.
    @Test func deathEndsTheScene() throws {
        let driver = try SceneDriver(timerScene(0x4100, behavior: 0x02))
        driver.host.statuses[speaker] = .dead
        try driver.start()
        #expect(try driver.frames(2) == [[.ending(.actorBehavior)], [.ended(.actorBehavior)]])
    }

    /// The start itself lifts the pause, so a pause by death has no effect there.
    @Test func aDeathPauseAtTheStartHasNoEffect() throws {
        let driver = try SceneDriver(timerScene(0x4100, behavior: 0x01))
        driver.host.statuses[speaker] = .dead
        try driver.start()
        #expect(try driver.frames(2) == [[], [.phaseStarted(0)]])
    }

    /// With both bits of one event set, the scene pauses and does not end.
    @Test func thePauseBitWinsOverTheEndBit() throws {
        for (status, bits) in [(SceneActorStatus.inCombat, UInt32(0x0C)), (.dead, 0x03)] {
            let driver = try playing(bits)
            driver.host.statuses[speaker] = status
            #expect(try driver.frames(1) == [[.paused]])
        }
    }

    /// Combat pauses the timer; after the fight it keeps the seconds it had counted.
    @Test func combatPausesAndTheTimerResumes() throws {
        let driver = try playing(0x04)
        driver.host.statuses[speaker] = .inCombat
        #expect(try driver.frames(1) == [[.paused]])
        #expect(try driver.frames(100).allSatisfy(\.isEmpty))
        driver.host.statuses[speaker] = []
        #expect(try driver.frames(1) == [[.resumed]])
        // 4 seconds are 64 frames. The start frame counts, and the pause does not.
        #expect(try driver.frames(62).allSatisfy(\.isEmpty))
        #expect(try driver.frames(1) == [[.actionCompleted(0)]])
    }

    /// The scene keeps one mark per kind of reason, so the first actor that leaves its
    /// fight lifts it for all.
    @Test func theFirstActorThatLeavesCombatResumesTheScene() throws {
        let partner = ReferenceKey.plugin(name: DialogueFixture.pluginName, objectID: 0x7701)
        let scene = try SceneFixture.timerScene(0x4100, actors: [
            TimerSceneActor(alias: 0, behavior: 0x04), TimerSceneActor(alias: 1, behavior: 0x04)
        ])
        let driver = SceneDriver(scene)
        driver.partner = partner
        try driver.start()
        _ = try driver.run(until: .actionStarted(0))
        driver.host.statuses = [speaker: .inCombat, partner: .inCombat]
        #expect(try driver.frames(1) == [[.paused]])
        driver.host.statuses = [partner: .inCombat]
        #expect(try driver.frames(1) == [[.resumed]])
    }

    /// A pause by death has no reason, so a later resume lifts it.
    @Test func aLaterResumeLiftsADeathPause() throws {
        let driver = try playing(0x01 | 0x10)
        driver.host.statuses[speaker] = .dead
        #expect(try driver.frames(2) == [[.paused], []])
        driver.host.statuses[speaker] = [.dead, .inPlayerDialogue]
        #expect(try driver.frames(1) == [[]])
        driver.host.statuses[speaker] = .dead
        #expect(try driver.frames(1) == [[.resumed]])
    }

    /// Of combat, dialogue, and watching a fight, only the first is tested at the join.
    @Test func aJoiningActorIsTestedForOneState() throws {
        let driver = try SceneDriver(timerScene(0x4100, behavior: 0x20))
        driver.host.statuses[speaker] = [.inCombat, .inPlayerDialogue]
        try driver.start()
        #expect(try driver.frames(2) == [[], [.phaseStarted(0)]])
        let talking = try SceneDriver(timerScene(0x4100, behavior: 0x20))
        talking.host.statuses[speaker] = .inPlayerDialogue
        try talking.start()
        #expect(try talking.frames(1) == [[.ending(.actorBehavior)]])
    }

    /// The first frame after a load has nothing to compare with, and a reason that nobody
    /// holds any more ends.
    @Test func aLoadedPauseEndsWithItsReason() throws {
        let driver = try playing(0x04)
        driver.host.statuses[speaker] = .inCombat
        try driver.tick()
        driver.pending.forget(driver.scenes[0].formID)
        #expect(try driver.frames(1) == [[]])
        driver.pending.forget(driver.scenes[0].formID)
        driver.host.statuses[speaker] = []
        #expect(try driver.frames(1) == [[.resumed]])
    }

    /// A resumed package starts at the top of its list.
    @Test func aResumeStartsThePackageAgain() throws {
        let driver = try SceneDriver(SceneFixture.packageScene())
        try driver.start()
        _ = try driver.run(until: .actionStarted(0))
        driver.host.statuses[speaker] = .walkingToPartner
        #expect(try driver.frames(1) == [[.paused]])
        #expect(driver.host.released.isEmpty)
        driver.host.statuses[speaker] = []
        #expect(try driver.frames(1) == [[.resumed]])
        #expect(driver.host.released == [speaker])
        #expect(driver.host.running[speaker] == [FormID(SceneFixture.walkPackage)])
    }

    /// The line itself goes on during a pause, but the pause after a looping line waits.
    @Test func aPauseHoldsOnlyTheLoopPauseOfALine() throws {
        let driver = try SceneDriver(SceneFixture.loopScene())
        driver.host.lineSeconds = 1
        try driver.start()
        _ = try driver.run(until: .actionStarted(0))
        driver.host.statuses[speaker] = .walkingToPartner
        _ = try driver.frames(80)
        driver.host.statuses[speaker] = []
        #expect(try driver.frames(1) == [[.resumed]])
        // The line ended in the pause, so the whole 2 seconds after it are left.
        #expect(try driver.frames(31).allSatisfy(\.isEmpty))
        #expect(try driver.frames(1)[0].first == .actionCompleted(0))
    }

    /// A dead or disabled actor's action is done at once when no flag ends the scene.
    @Test func aDeadActorsActionIsDone() throws {
        for status in [SceneActorStatus.dead, .disabled] {
            let driver = try SceneDriver(SceneFixture.scene())
            driver.host.statuses[speaker] = status
            try driver.start()
            #expect(try driver.frames(4)[3].contains(.actorUnavailable(0)))
        }
    }

    /// An action whose actor talks to the player is skipped and does not hold its phase.
    @Test func anActorTalkingToThePlayerDoesNotHoldThePhase() throws {
        let driver = try SceneDriver(SceneFixture.scene())
        driver.host.statuses[speaker] = .inPlayerDialogue
        try driver.start()
        #expect(try driver.frames(4)[3].last == .phaseCompleted(0, byConditions: false))
    }
}
