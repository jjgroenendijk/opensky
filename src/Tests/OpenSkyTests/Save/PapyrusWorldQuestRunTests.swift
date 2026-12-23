// One run of a quest as its scripts see it: a stage call waits for its own fragments, a
// "Run Once" quest keeps its scripts, and `Quest.Reset` in its four cases.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusWorldQuestRunTests {
    private static let fragmentScript = PapyrusQuestFixture.fragmentScript
    private static let questKey = PapyrusQuestFixture.questKey

    private static func fragment(_ stage: UInt16, _ function: String) -> QuestFixture.Fragment {
        QuestFixture.Fragment(stage: stage, script: fragmentScript, function: function)
    }

    /// `SetStage(stage)`, then a note, so the note shows when the call returned.
    private static func setStageThenNote(_ stage: UInt16, _ note: String) -> PexFunction {
        PexFixture.runtimeFunction(
            instructions: PapyrusQuestFixture.setStageBody(stage).instructions
                + PapyrusWorldFixture.probeBody(note: note).instructions
        )
    }

    private static func call(
        _ session: PapyrusWorldFixture.Session, _ function: String,
        _ arguments: [PapyrusValue] = [], returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        PapyrusWorldFixture.registry(for: session).invoke(PapyrusWorldFixture.methodCall(
            "Quest", function, receiver: session.world.objectHandle(for: questKey),
            arguments: arguments, returnType: returnType
        ))
    }

    private static func session(
        startGameEnabled: Bool = true, runsOnce: Bool = false
    ) throws -> PapyrusWorldFixture.Session {
        let session = try PapyrusQuestFixture.session(quest: PapyrusQuestFixture.quest(
            startGameEnabled: startGameEnabled, runsOnce: runsOnce,
            fragments: [fragment(PapyrusQuestFixture.shutDownStage, "Fragment_0")]
        ))
        PapyrusWorldFixture.drain(session.world)
        return session
    }

    /// A fragment that sets a stage waits for that stage's fragments, and the first caller
    /// waits for both.
    @Test func aStageCallReturnsAfterItsOwnFragments() throws {
        let quest = try PapyrusQuestFixture.quest(
            fragments: [Self.fragment(10, "Fragment_0"), Self.fragment(20, "Fragment_1")]
        )
        let caller = PexFixture.runtimeObject(
            name: PapyrusQuestFixture.questScript,
            parent: "Quest",
            states: [PapyrusTestSupport.state(functions: [
                ("OnProbeAdvance", Self.setStageThenNote(10, "caller"))
            ])]
        )
        let objects = PapyrusQuestFixture.objects(fragmentFunctions: [
            ("Fragment_0", Self.setStageThenNote(20, "ten")),
            ("Fragment_1", PapyrusWorldFixture.probeBody(note: "twenty"))
        ]).filter { $0.name != PapyrusQuestFixture.questScript } + [caller]
        let session = PapyrusQuestFixture.session(quest: quest, objects: objects)
        PapyrusWorldFixture.drain(session.world)
        session.world.enqueue(PapyrusScriptEvent(
            target: PapyrusQuestFixture.instanceKey(PapyrusQuestFixture.questScript),
            functionName: "OnProbeAdvance", arguments: []
        ))
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes.suffix(3) == ["twenty", "ten", "caller"])
    }

    /// All scripts of one quest are one object to a script that compares them.
    @Test func scriptsOfOneQuestCompareAsOneObject() throws {
        let world = try Self.session().world
        let quest = try #require(world.instancesByKey[
            PapyrusQuestFixture.instanceKey(PapyrusQuestFixture.questScript)
        ])
        let fragment = try #require(world.instancesByKey[
            PapyrusQuestFixture.instanceKey(Self.fragmentScript)
        ])
        #expect(quest != fragment)
        #expect(world.activationRuns.isSameObject(quest, fragment))
        #expect(!world.activationRuns.isSameObject(quest, world.objectHandle(for: .player)))
    }

    @Test func aRunOnceQuestKeepsItsScriptsAtItsNextStart() throws {
        let session = try Self.session(runsOnce: true)
        let handle = try #require(session.world.instancesByKey[
            PapyrusQuestFixture.instanceKey(PapyrusQuestFixture.questScript)
        ])
        try #require(session.world.runtime.instance(for: handle)).activeState = "busy"
        try session.bridge.stopQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(session.world)
        try session.bridge.questScripts.startQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes.filter { $0 == "quest.oninit" }.count == 1)
        #expect(session.world.runtime.instance(for: handle)?.activeState == "busy")
    }

    // MARK: - Reset

    @Test func aResetStartGameQuestRunsOnWithoutItsProgress() throws {
        let session = try Self.session()
        try session.bridge.setQuestStage(10, for: Self.questKey)
        #expect(Self.call(session, "Reset") == .returned(.none))
        let state = try PapyrusQuestFixture.state(session)
        #expect(state.isRunning && !state.isStageDone(10))
    }

    @Test func aResetStoppedStartGameQuestStartsAgain() throws {
        let session = try Self.session()
        try session.bridge.stopQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(session.world)
        #expect(Self.call(session, "Reset") == .returned(.none))
        #expect(try PapyrusQuestFixture.state(session).isStarting)
        PapyrusWorldFixture.drain(session.world)
        #expect(try PapyrusQuestFixture.state(session).reportsRunning)
    }

    /// Another running quest stops, and its shut-down stage runs.
    @Test func aResetOfAnotherRunningQuestStopsIt() throws {
        let session = try Self.session(startGameEnabled: false)
        try session.bridge.questScripts.startQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(session.world)
        #expect(Self.call(session, "Reset") == .returned(.none))
        #expect(try PapyrusQuestFixture.state(session).isStopping)
        PapyrusWorldFixture.drain(session.world)
        #expect(try PapyrusQuestFixture.state(session).reportsStopped)
        #expect(session.dispatch.notes.contains("fragment.10"))
    }

    @Test func aResetOfAnotherStoppedQuestOnlyClearsIt() throws {
        let session = try Self.session(startGameEnabled: false)
        #expect(Self.call(session, "Reset") == .returned(.none))
        let state = try PapyrusQuestFixture.state(session)
        #expect(state.reportsStopped && !state.isBusy && state.stagesReached.isEmpty)
    }

    // MARK: - Aliases and tracking

    @Test func getAliasGivesTheAliasAndNoneForAnUnknownOne() throws {
        let quest = try PapyrusQuestFixture.quest(aliases: PapyrusQuestFixture.forcedAlias())
        let session = PapyrusQuestFixture.session(quest: quest)
        let id = PapyrusValue.integer(Int32(PapyrusQuestFixture.aliasID))
        let found = Self.call(session, "GetAlias", [id], returnType: .object("Alias"))
        let slot = PapyrusAliasSlot(quest: Self.questKey, aliasID: PapyrusQuestFixture.aliasID)
        #expect(found == .returned(.object(session.world.questRuns.aliasSlotHandle(slot))))
        for unknown in [Int32(99), -1] {
            #expect(Self.call(
                session, "GetAlias", [.integer(unknown)], returnType: .object("Alias")
            ) == .returned(.none))
        }
    }

    @Test func setActiveWritesTheTrackingMark() throws {
        let session = try Self.session()
        let quests = session.bridge.questScripts
        #expect(Self.call(session, "SetActive", [.boolean(false)]) == .returned(.none))
        #expect(try !quests.isQuestTracked(Self.questKey))
        #expect(Self.call(session, "SetActive", [.boolean(true)]) == .returned(.none))
        #expect(Self.call(session, "IsActive", returnType: .boolean) == .returned(.boolean(true)))
    }

    // MARK: - A start and a stop that wait

    /// Only the fragments of stages flagged start-up or shut-down hold up a stop
    /// (docs/skyrim/quests/start-and-stop.md).
    @Test func aFragmentOfAnotherStageDoesNotHoldUpTheStop() throws {
        let quest = try PapyrusQuestFixture.quest(fragments: [Self.fragment(10, "Fragment_0")])
        let session = PapyrusQuestFixture.session(
            quest: quest,
            objects: PapyrusQuestFixture.objects(fragmentFunctions: [
                ("Fragment_0", PapyrusWorldFixture.probeBody(note: "ten", waitSeconds: 1000))
            ])
        )
        PapyrusWorldFixture.drain(session.world)
        try session.bridge.setQuestStage(10, for: Self.questKey)
        PapyrusWorldFixture.drain(session.world)
        try session.bridge.stopQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(session.world)
        #expect(try PapyrusQuestFixture.state(session).reportsStopped)
    }

    /// A shut-down fragment that starts its own quest and waits for the answer waits for ever.
    @Test func aShutDownFragmentThatWaitsHoldsTheStop() throws {
        let session = try PapyrusQuestFixture.session(
            quest: PapyrusQuestFixture.quest(fragments: [
                Self.fragment(PapyrusQuestFixture.shutDownStage, "Fragment_0")
            ]),
            objects: PapyrusQuestFixture.objects(fragmentFunctions: [
                ("Fragment_0", PapyrusWorldFixture.probeBody(note: "end", waitSeconds: 1000))
            ])
        )
        PapyrusWorldFixture.drain(session.world)
        try session.bridge.stopQuest(for: Self.questKey)
        PapyrusWorldFixture.drain(session.world)
        #expect(try PapyrusQuestFixture.state(session).awaitsStop)
        let scripts = session.bridge.questScripts
        #expect(try scripts.requestQuestStart(for: Self.questKey, stage: nil) == .waitsForStop)
    }

    @Test func aRunOnceQuestThatStopsRefusesAStartAtOnce() throws {
        let session = try Self.session(runsOnce: true)
        try session.bridge.stopQuest(for: Self.questKey)
        #expect(try PapyrusQuestFixture.state(session).awaitsStop)
        #expect(try session.bridge.questScripts
            .requestQuestStart(for: Self.questKey, stage: nil) == .answered(false))
    }

    /// A shut-down fragment starts its own quest. The quest holds no alias and its fill
    /// fails, so the call answers false and the stop can end.
    @Test func aHopelessStartDuringAStopAnswersFalse() throws {
        let startThenNote = PexFixture.runtimeFunction(instructions: [
            PapyrusTestSupport.instruction(
                .callMethod, .identifier("Start"), .identifier("self"),
                .identifier("::nonevar"), .integer(0)
            )
        ] + PapyrusWorldFixture.probeBody(note: "end").instructions)
        for (aliases, ends) in [
            (Data(), false),
            (QuestFixture.alias(id: 0, name: "Victim", fill: QuestFixture.word(
                "ALFE", FourCC("KILL").rawValue
            )), true)
        ] {
            let session = try PapyrusQuestFixture.session(
                quest: PapyrusQuestFixture.quest(
                    fragments: [Self.fragment(PapyrusQuestFixture.shutDownStage, "Fragment_0")],
                    aliases: aliases
                ),
                objects: PapyrusQuestFixture.objects(
                    fragmentFunctions: [("Fragment_0", startThenNote)]
                )
            )
            PapyrusWorldFixture.drain(session.world)
            try session.bridge.stopQuest(for: Self.questKey)
            for _ in 0 ..< 10 {
                session.world.scriptEvents.stepFixed()
            }
            #expect(session.dispatch.notes.contains("end") == ends)
            #expect(try PapyrusQuestFixture.state(session).awaitsStop == !ends)
        }
    }
}
