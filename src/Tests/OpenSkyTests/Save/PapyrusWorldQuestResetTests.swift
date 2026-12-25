// The reset of a quest's scripts at its next start, by
// docs/skyrim/scripting/papyrus-quests.md#instances.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusWorldQuestResetTests {
    private static let questKey = PapyrusQuestFixture.questKey

    /// A session whose quest script runs `events`. The fragment script has no `OnInit`,
    /// so the notes hold only what `events` wrote.
    private static func session(
        events: [(String, PexFunction)]
    ) throws -> PapyrusWorldFixture.Session {
        let script = PexFixture.runtimeObject(
            name: PapyrusQuestFixture.questScript, parent: "Quest",
            states: [PapyrusTestSupport.state(functions: events)]
        )
        let objects = PapyrusQuestFixture.objects(fragmentFunctions: [
            ("Fragment_0", PapyrusWorldFixture.probeBody(note: "fragment.10"))
        ])
        let session = try PapyrusQuestFixture.session(
            quest: PapyrusQuestFixture.quest(),
            objects: objects.filter { $0.name != PapyrusQuestFixture.questScript } + [script]
        )
        PapyrusWorldFixture.drain(session.world)
        return session
    }

    private static func restart(_ session: PapyrusWorldFixture.Session) throws {
        try session.bridge.stopQuest(for: questKey)
        PapyrusWorldFixture.drain(session.world)
        try session.bridge.questScripts.startQuest(for: questKey)
    }

    private static func step(_ session: PapyrusWorldFixture.Session, count: Int) {
        for _ in 0 ..< count {
            session.world.scriptEvents.stepFixed()
        }
    }

    /// A waiting call gives up the lock, so the reset comes first and the call goes on.
    @Test func aWaitingCallGoesOnAfterTheReset() throws {
        let script = PapyrusQuestFixture.instanceKey(PapyrusQuestFixture.questScript)
        let session = try Self.session(events: [
            ("OnInit", PapyrusWorldFixture.probeBody(note: "init")),
            ("OnProbeAdvance", PapyrusWorldFixture.probeBody(note: "after", waitSeconds: 2))
        ])
        session.world.enqueue(PapyrusScriptEvent(
            target: script, functionName: "OnProbeAdvance", arguments: []
        ))
        PapyrusWorldFixture.drain(session.world)
        let handle = try #require(session.world.instancesByKey[script])
        try Self.restart(session)
        #expect(session.world.instancesByKey[script] == handle)
        #expect(session.world.waitingResets.isEmpty)
        Self.step(session, count: 90)
        #expect(session.dispatch.notes == ["init", "init", "after"])
    }

    /// `OnInit` keeps the lock while it waits, so the reset waits for its end.
    @Test func aResetWaitsForTheLockOfItsScript() throws {
        let script = PapyrusQuestFixture.instanceKey(PapyrusQuestFixture.questScript)
        let session = try Self.session(events: [
            ("OnInit", PapyrusWorldFixture.probeBody(note: "init", waitSeconds: 2)),
            ("OnProbeAdvance", PapyrusWorldFixture.probeBody(note: "event"))
        ])
        let handle = try #require(session.world.instancesByKey[script])
        try #require(session.world.runtime.instance(for: handle)).activeState = "busy"
        try Self.restart(session)
        #expect(session.world.waitingResets.count == 1)
        #expect(session.world.runtime.instance(for: handle)?.activeState == "busy")
        session.world.enqueue(PapyrusScriptEvent(
            target: script, functionName: "OnProbeAdvance", arguments: []
        ))
        Self.step(session, count: 150)
        #expect(session.dispatch.notes == ["init", "init", "event"])
        #expect(session.world.waitingResets.isEmpty)
        #expect(session.world.runtime.instance(for: handle)?.activeState.isEmpty == true)
    }

    @Test func aResetDropsTheScriptsThatTheQuestNoLongerHas() throws {
        let world = try Self.session(events: []).world
        world.questRuns.resetScripts(
            of: Self.questKey, to: [], formIDResolver: PapyrusWorldFixture.resolver
        )
        #expect(world.questRuns.scriptKeys(of: Self.questKey).isEmpty)
        #expect(world.instancesByKey.keys.allSatisfy { $0.reference != Self.questKey })
    }
}
