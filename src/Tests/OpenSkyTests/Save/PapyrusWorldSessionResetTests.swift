// A load over a running session: the scripts of the old session go, a stopped quest is still
// reset at its next start, and the fragments that waited still hold their quest
// (docs/opensky/scripting/papyrus-world.md#script-state-in-a-save).

import Foundation
import OpenSkyConditions
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusWorldSessionResetTests {
    private static let questKey = PapyrusQuestFixture.questKey
    private static let scriptKey = PapyrusQuestFixture.instanceKey(PapyrusQuestFixture.questScript)
    private static let aliasKey = PapyrusQuestFixture.aliasInstanceKey(
        PapyrusQuestFixture.aliasScript
    )
    /// Keeps the world of each coordinator alive.
    private let scriptWorld = QuestlessScriptWorld()

    /// What a save of `session` holds for its scripts, loaded over `target`.
    private func load(
        _ session: PapyrusWorldFixture.Session, over target: PapyrusWorldFixture.Session
    ) {
        let lifecycle = session.world.lifecycle
        let instances = lifecycle.instanceStates()
        let timers = lifecycle.timerStates()
        let calls = lifecycle.callStates()
        target.worldState.restore(from: session.worldState.snapshot())
        ScriptCoordinator(world: scriptWorld, runtime: target.world, bridge: target.bridge)
            .restore(instances: instances, timers: timers, calls: calls)
    }

    private func setState(_ state: String, in session: PapyrusWorldFixture.Session) throws {
        let handle = try #require(session.world.instancesByKey[Self.scriptKey])
        try #require(session.world.runtime.instance(for: handle)).activeState = state
    }

    private func state(in session: PapyrusWorldFixture.Session) throws -> String {
        let handle = try #require(session.world.instancesByKey[Self.scriptKey])
        return try #require(session.world.runtime.instance(for: handle)).activeState
    }

    @Test func aLoadDropsTheScriptsOfTheOldSession() throws {
        let quest = try PapyrusQuestFixture.quest(startGameEnabled: false)
        let saved = PapyrusQuestFixture.session(quest: quest)
        let live = PapyrusQuestFixture.session(quest: quest)
        try live.bridge.questScripts.startQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(live.world)
        #expect(live.world.questInstanceKeys.count == 2)

        load(saved, over: live)
        #expect(live.world.instancesByKey.isEmpty)
        #expect(live.world.questInstanceKeys.isEmpty)
        #expect(live.world.persistentKeys.isEmpty)
    }

    /// A script that runs in both sessions starts from the save, not from the old values.
    @Test func aLoadMakesAScriptThatRunsInBothSessionsAgain() throws {
        let quest = try PapyrusQuestFixture.quest()
        let live = PapyrusQuestFixture.session(quest: quest)
        PapyrusWorldFixture.drain(live.world)
        let old = try #require(live.world.instancesByKey[Self.scriptKey])
        try setState("busy", in: live)
        ScriptCoordinator(world: scriptWorld, runtime: live.world, bridge: live.bridge)
            .restore(instances: [], timers: [])
        #expect(live.world.instancesByKey[Self.scriptKey] != old)
        #expect(try state(in: live).isEmpty)
    }

    /// The cells stay attached over the load, so their next attach is the first one again.
    @Test func aCellThatStaysAttachedAttachesItsScriptsAgain() throws {
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: 1, scripts: [VMADFixture.Script("AScript", properties: [])]
        )
        let session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.fullEventScript("AScript")], entries: [entry]
        )
        PapyrusWorldFixture.drain(session.world)
        let before = session.dispatch.notes.count { $0 == "ascript.onload" }
        #expect(before == 1)
        session.world.lifecycle.resetSession()
        #expect(session.world.instancesByKey.isEmpty)

        session.world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([entry]),
            formIDResolver: PapyrusWorldFixture.resolver, firstIntegration: false
        )
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes.count { $0 == "ascript.onload" } == 2)
        #expect(session.world.cellsToReattach.isEmpty)
    }

    /// The scripts of a stopped quest stay, and the next start makes them new. A load
    /// between the two changes nothing.
    @Test func aQuestStoppedBeforeTheSaveIsResetAtItsNextStart() throws {
        let quest = try PapyrusQuestFixture.quest(
            aliases: PapyrusQuestFixture.forcedAlias(),
            aliasScripts: [PapyrusQuestFixture.aliasScriptSection()]
        )
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: PapyrusQuestFixture.aliasReferenceObjectID, scripts: []
        )
        let objects = PapyrusQuestFixture.objects([PapyrusQuestFixture.aliasScriptObject()])
        let saved = PapyrusQuestFixture.session(quest: quest, objects: objects, entries: [entry])
        PapyrusWorldFixture.drain(saved.world)
        try setState("busy", in: saved)
        try saved.bridge.stopQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(saved.world)
        #expect(saved.world.stoppedAliasKeys == [Self.aliasKey])

        let live = PapyrusQuestFixture.session(
            quest: quest, objects: objects, entries: [entry], attachQuests: false
        )
        load(saved, over: live)
        #expect(live.world.questInstanceKeys == saved.world.questInstanceKeys)
        #expect(live.world.stoppedAliasKeys == [Self.aliasKey])
        #expect(try state(in: live) == "busy")

        PapyrusWorldFixture.drain(live.world)
        try live.bridge.questScripts.startQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(live.world)
        #expect(try state(in: live).isEmpty)
        #expect(live.dispatch.notes.count { $0 == "quest.oninit" } == 1)
    }

    /// A stop saved while its shut-down fragment waits ends only after that fragment.
    @Test func aSavedShutDownFragmentStillHoldsTheStop() throws {
        let quest = try PapyrusQuestFixture.quest(fragments: [QuestFixture.Fragment(
            stage: PapyrusQuestFixture.shutDownStage,
            script: PapyrusQuestFixture.fragmentScript, function: "Fragment_0"
        )])
        let objects = PapyrusQuestFixture.objects(fragmentFunctions: [
            ("Fragment_0", PapyrusWorldFixture.probeBody(note: "shutdown"))
        ])
        let saved = PapyrusQuestFixture.session(quest: quest, objects: objects)
        PapyrusWorldFixture.drain(saved.world)
        try saved.bridge.stopQuest(for: Self.questKey)
        while
            saved.world.lifecycle.callStates().fragmentEvents.isEmpty,
            try PapyrusQuestFixture.state(saved).awaitsStop
        {
            saved.bridge.questScripts.advancePhases()
        }
        let calls = saved.world.lifecycle.callStates()
        #expect(calls.fragmentEvents.map(\.mark.holdsPhase) == [true])

        let live = PapyrusQuestFixture.session(quest: quest, objects: objects)
        load(saved, over: live)
        live.bridge.questScripts.advancePhases()
        #expect(try PapyrusQuestFixture.state(live).awaitsStop)
        PapyrusWorldFixture.drain(live.world)
        #expect(live.dispatch.notes.contains("shutdown"))
        #expect(try !PapyrusQuestFixture.state(live).awaitsStop)
        #expect(try PapyrusQuestFixture.state(live).reportsStopped)
    }

    /// The queue waits for the menu to close, but a stop that already began goes on.
    @Test func aStopGoesOnWhileAMenuPausesTheGame() throws {
        let session = try PapyrusQuestFixture.session(quest: PapyrusQuestFixture.quest())
        PapyrusWorldFixture.drain(session.world)
        try session.bridge.stopQuest(for: Self.questKey)
        #expect(try PapyrusQuestFixture.state(session).awaitsStop)
        for _ in 0 ..< 4 {
            session.world.timers.stepMenuTime()
        }
        #expect(try !PapyrusQuestFixture.state(session).awaitsStop)
    }

    @Test func aQueuedStartWaitsForTheMenuToClose() throws {
        let session = try PapyrusQuestFixture.session(
            quest: PapyrusQuestFixture.quest(startGameEnabled: false)
        )
        let scripts = session.bridge.questScripts
        #expect(try scripts.requestQuestStart(for: Self.questKey, stage: nil) == .queued)
        for _ in 0 ..< 4 {
            session.world.timers.stepMenuTime()
        }
        #expect(try PapyrusQuestFixture.state(session).start.phase == .queued)
    }

    /// A call that waits for a story event asks for it by number after the load.
    @Test func aRestoredStoryWaitIsAnsweredByItsEvent() throws {
        let story = StoryQueueStub()
        let quest = try PapyrusQuestFixture.quest(fragments: [QuestFixture.Fragment(
            stage: 10, script: PapyrusQuestFixture.fragmentScript, function: "Fragment_0"
        )])
        let objects = PapyrusQuestFixture.objects(fragmentFunctions: [
            ("Fragment_0", PapyrusWorldFixture.probeBody(note: "went on", waitSeconds: 1000))
        ])
        let session = PapyrusQuestFixture.session(quest: quest, objects: objects)
        session.bridge.ports.story = story
        PapyrusWorldFixture.drain(session.world)
        try session.bridge.setQuestStage(10, for: Self.questKey)
        PapyrusWorldFixture.drain(session.world)
        var calls = session.world.lifecycle.callStates()
        #expect(calls.calls.count == 1)
        calls.calls[0].wake = .storyWalk(5)
        session.world.lifecycle.restore(calls: calls)
        #expect(session.world.lifecycle.callStates().calls.map(\.wake) == [.storyWalk(5)])

        session.world.scriptEvents.stepFixed()
        let answer = try #require(story.answers[5])
        #expect(!session.dispatch.notes.contains("went on"))
        answer(true)
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes.contains("went on"))
        #expect(session.world.storyWalkWaits.isEmpty)
    }
}

/// Keeps who waits for which event, and lets the test answer.
private final class StoryQueueStub: PapyrusStoryBridge {
    var answers: [UInt64: (Bool) -> Void] = [:]
    let newestStoryEventNumber: UInt64 = 0
    let storyQueueHasTime = true

    func sendStoryEvent(_: StoryEventData, answer _: ((Bool) -> Void)?) {}

    func awaitStoryEvent(_ number: UInt64, answer: @escaping (Bool) -> Void) {
        answers[number] = answer
    }

    func beginStoryQueueFrame() {}

    func walkQueuedStoryEvents() {}

    func sayTopicLine(
        topic _: FormID, speaker _: ReferenceKey, speakAs _: ReferenceKey?, inPlayersHead _: Bool
    ) -> Bool {
        false
    }

    func dialogueTarget(of _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    func startScene(_: FormID, force _: Bool) -> Bool {
        false
    }

    func stopScene(_: FormID) {}

    func isScenePlaying(_: FormID) -> Bool {
        false
    }

    func currentScene(of _: ReferenceKey) -> FormID? {
        nil
    }
}
