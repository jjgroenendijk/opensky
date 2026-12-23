// Conversation scenes: the scenes of a quest that starts from the actor dialogue
// event. See docs/skyrim/dialogue/conversation-scenes.md.

import Foundation
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
import OpenSkyDialogueInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldState
import Testing

@MainActor
struct SceneConversationTests {
    private let speaker = DialogueRuntimeFixture.speakerKey
    private let partner = ReferenceKey.plugin(name: DialogueFixture.pluginName, objectID: 0x7701)

    /// One phase with a 4 second timer, and aliases 0 and 1 as its actors.
    private func scene(_ id: UInt32 = 0x4200, isConversation: Bool = true) throws -> CatalogScene {
        try SceneFixture.timerScene(
            id, actors: [TimerSceneActor(alias: 0), TimerSceneActor(alias: 1)],
            isConversation: isConversation
        )
    }

    private func driver(_ scenes: [CatalogScene]) -> SceneDriver {
        let driver = SceneDriver(scenes)
        driver.partner = partner
        return driver
    }

    /// The walk is asked whatever the partner's loaded state is, and the scene waits for it
    /// with no time limit. A pair that stands together begins with no pause.
    @Test func itWaitsForTheWalkToAPartnerWithNoLoadedBody() throws {
        let driver = try driver([scene()])
        driver.host.unloaded = [partner]
        driver.host.partnersMet = false
        try driver.start()
        #expect(try driver.frames(1) == [[.waitingForPartners]])
        #expect(driver.state()?.stage == .held)
        #expect(try driver.tick(100).isEmpty, "there is no time limit")
        driver.host.partnersMet = true
        #expect(try driver.frames(1) == [[.phaseStarted(0)]])
    }

    /// After its last phase the scene waits `fAIWalkAwayTimerForConversation`, 2 s.
    @Test func itWaitsTwoSecondsAfterItsLastPhase() throws {
        let driver = try driver([scene()])
        try driver.start()
        let steps = try driver.run(until: .phaseCompleted(0, byConditions: false))
        #expect(steps.contains(.phaseCompleted(0, byConditions: false)))
        let since = driver.now
        #expect(try driver.run(until: .ending(.finished)).contains(.ending(.finished)))
        let waited = driver.now - since
        #expect(waited >= 2 && waited < 2.5, "\(waited)")
        #expect(try driver.frames(1) == [[.ended(.finished)]])
    }

    /// The game stops a waiting scene whose pair may not talk, once its turn has come.
    @Test func itEndsWhenThePairCannotTalk() throws {
        let blocked: [(ReferenceKey, SceneActorStatus)] = [
            (speaker, .farFromPlayer), (speaker, .talkForbidden), (speaker, .inPlayerDialogue),
            (speaker, .changingSeat), (speaker, .countsDown), (speaker, .helpless),
            (speaker, .asleep), (partner, .inCombat), (partner, .talkForbidden),
            (partner, .inPlayerDialogue), (partner, .helpless), (partner, .asleep)
        ]
        for (actor, status) in blocked {
            let driver = try driver([scene()])
            driver.host.statuses[actor] = status
            try driver.start()
            #expect(try driver.frames(2).last?.last == .ended(.stopped), "\(status)")
            #expect(driver.host.endedPairs == [[speaker, partner]], "the pair is free")
        }
        let noBody = try driver([scene()])
        noBody.host.unloaded = [speaker]
        noBody.pending.conversationGap = 10
        try noBody.start()
        #expect(try noBody.frames(1) == [[.waitingForConversation]], "not its turn yet")
        #expect(try noBody.run(until: .ended(.stopped)).last == .ended(.stopped))
        let stairs = try driver([scene()])
        stairs.host.isLevel = false
        try stairs.start()
        #expect(try stairs.frames(2).last?.last == .ended(.stopped))
        // The second actor may sit down, and its own countdown with the player does not count.
        let sitting = try driver([scene()])
        sitting.host.statuses[partner] = [.changingSeat, .countsDown]
        try sitting.start()
        #expect(try !sitting.run(until: .phaseStarted(0), limit: 5).isEmpty)
        #expect(sitting.state() != nil)
    }

    @Test func aNewPackageStopsItOnlyWhileItWaitsForTheWalk() throws {
        let driver = try driver([scene()])
        driver.host.partnersMet = false
        driver.host.packages[partner] = FormID(0x10)
        try driver.start()
        try driver.frames(3)
        #expect(driver.state()?.stage == .held)
        driver.host.packages[partner] = FormID(0x11)
        #expect(try driver.frames(2) == [[.ending(.stopped)], [.ended(.stopped)]])

        driver.host.partnersMet = true
        try driver.start()
        try driver.frames(4)
        driver.host.packages[partner] = nil
        #expect(try driver.frames(2).allSatisfy(\.isEmpty))
        #expect(driver.state() != nil)
    }

    /// Nobody walks after a refusal, so neither a new package nor a death ends the wait.
    @Test func aRefusedWalkLeavesTheSceneWaiting() throws {
        let driver = try driver([scene()])
        driver.host.partnersMet = false
        driver.host.walkRefused = true
        driver.host.packages[partner] = FormID(0x10)
        try driver.start()
        try driver.frames(3)
        driver.host.packages[partner] = FormID(0x11)
        driver.host.statuses[partner] = .dead
        #expect(try driver.frames(3).allSatisfy(\.isEmpty))
        #expect(driver.state()?.stage == .held)
        #expect(driver.host.endedPairs.isEmpty)
    }

    @Test func itWaitsWithoutASecondPartner() throws {
        let driver = try driver([scene()])
        driver.partner = nil
        try driver.start()
        #expect(try driver.frames(2) == [[.waitingForConversation], []])
    }

    @Test func anotherSceneWithUnloadedActorsStillPlays() throws {
        let driver = try driver([scene(isConversation: false)])
        driver.host.unloaded = [speaker, partner]
        driver.host.partnersMet = false
        try driver.start()
        #expect(try driver.run(until: .phaseStarted(0), limit: 5).last == .phaseStarted(0))
    }

    /// Before the start, "end on death" ends the scene also in the gap. Without the flag the
    /// pair's check finds the dead partner once the gap is over.
    @Test func aDeadPartnerEndsIt() throws {
        let flagged = try driver([SceneFixture.timerScene(
            0x4200, actors: [
                TimerSceneActor(alias: 0),
                TimerSceneActor(alias: 1, behavior: SceneActor.Behavior.deathEnd.rawValue)
            ], isConversation: true
        )])
        flagged.pending.conversationGap = 10
        flagged.host.statuses[partner] = .dead
        try flagged.start()
        #expect(try flagged.frames(1) == [[.ending(.actorBehavior)]])
        let waiting = try driver([scene()])
        waiting.pending.conversationGap = SceneDriver.frame * 3
        waiting.host.statuses[partner] = .dead
        try waiting.start()
        #expect(try waiting.frames(1) == [[.waitingForConversation]])
        #expect(try waiting.run(until: .ended(.stopped), limit: 6).last == .ended(.stopped))
        let walking = try driver([scene()])
        walking.host.partnersMet = false
        try walking.start()
        try walking.frames(2)
        walking.host.statuses[partner] = .dead
        #expect(try walking.frames(2).last == [.ended(.actorBehavior)])
    }

    /// The gap is drawn when the scene takes its pair, and is 0 again when it ends.
    @Test func theGapBeginsWithAConversationAndEndsWithIt() throws {
        let first = try scene(0x4200)
        let second = try scene(0x4201)
        let driver = driver([first, second])
        try driver.start(first)
        try driver.frames(8)
        #expect(driver.pending.conversationGap == 6, "it stands still while one plays")
        try driver.start(second)
        let events = try driver.tick()
        #expect(driver.steps(events, of: second) == [.waitingForConversation])
        #expect(driver.steps(events) == [.ending(.interrupted)], "it frees its actors")
        try driver.tick()
        #expect(driver.state(of: first) == nil)
        #expect(driver.state(of: second)?.stage == .held, "the next pair begins at once")
    }

    /// The gap is set first, then the waiting conversation stops the interruptible scene that
    /// holds its partner. The end of a plain scene leaves the gap alone.
    @Test func aWaitingConversationStopsTheInterruptibleSceneOfItsPartner() throws {
        let talk = try scene(0x4200)
        let plain = try SceneFixture.timerScene(
            0x4201, sceneFlags: 0x10, actors: [TimerSceneActor(alias: 0)]
        )
        let driver = driver([talk, plain])
        try driver.start(plain)
        try driver.tick()
        try driver.start(talk)
        let events = try driver.tick()
        let stopped = driver.steps(events, of: plain)
        #expect(stopped == [.ending(.interrupted), .ended(.interrupted)], "its turn comes later")
        #expect(driver.pending.conversationGap == 1)
        try driver.frames(8)
        #expect(driver.state(of: plain) == nil)
        #expect(driver.state(of: talk)?.stage == .waiting)
        try driver.frames(10)
        #expect(driver.state(of: talk)?.holdsActors == true)
    }

    /// A partner in another scene gives the waiting pair a gap of 1 second.
    @Test func aBusyPartnerPutsTheConversationOffForASecond() throws {
        let talk = try scene(0x4200)
        let plain = try scene(0x4201, isConversation: false)
        let driver = driver([talk, plain])
        try driver.start(plain)
        try driver.tick()
        try driver.start(talk)
        try driver.tick()
        #expect(driver.pending.conversationGap == 1)
        try driver.runtime().stop(plain.formID)
        try driver.frames(8)
        #expect(driver.state(of: talk)?.stage == .waiting)
        try driver.frames(10)
        #expect(driver.state(of: talk)?.holdsActors == true)
    }

    /// Only the walk test lifts the pause of a conversation scene.
    @Test func aPausedConversationWaitsForItsPairToMeet() throws {
        let talk = try SceneFixture.timerScene(
            0x4200, actors: [
                TimerSceneActor(alias: 0, behavior: SceneActor.Behavior.combatPause.rawValue),
                TimerSceneActor(alias: 1)
            ], isConversation: true
        )
        let driver = driver([talk])
        try driver.start()
        try driver.frames(5)
        driver.host.statuses[speaker] = .inCombat
        #expect(try driver.frames(1) == [[.paused]])
        driver.host.statuses[speaker] = nil
        driver.host.partnersMet = false
        #expect(try driver.frames(3).allSatisfy(\.isEmpty))
        driver.host.partnersMet = true
        #expect(try driver.frames(1) == [[.resumed]])
    }

    /// A scene that needs a partner stops the conversation that holds it.
    @Test func aConversationGivesWayLikeAnInterruptibleScene() throws {
        let talk = try scene(0x4200)
        let plain = try scene(0x4201, isConversation: false)
        let driver = driver([talk, plain])
        try driver.start(talk)
        try driver.frames(3)
        try driver.start(plain)
        var steps: [SceneStep] = []
        for _ in 0 ..< 3 {
            steps += try driver.steps(driver.tick(), of: talk)
        }
        #expect(steps == [.ending(.interrupted), .ended(.interrupted)])
        #expect(driver.state(of: plain)?.holdsActors == true)
    }

    /// A speaker that still talks with the player holds its line with no time limit.
    @Test func aLineWaitsUntilItsSpeakerFacesThePlayer() throws {
        let driver = try SceneDriver(SceneFixture.turningScene())
        driver.partner = partner
        driver.host.faces = false
        try driver.start()
        let turning = try driver.run(until: .turningToPlayer(0), limit: 40)
        #expect(turning.contains(.turningToPlayer(0)))
        #expect(try driver.tick(10).isEmpty)
        driver.host.faces = true
        let line = try driver.frames(1).joined().contains { step in
            if case .line = step {
                true
            } else {
                false
            }
        }
        #expect(line)
    }
}
