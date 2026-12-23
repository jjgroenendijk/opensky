// A load after a restart of the app: the new session holds no script yet, so the load reads
// the scripts that the save names (docs/opensky/scripting/papyrus-world.md#script-state-in-a-save).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusSavedScriptTests {
    private static let trigger = "OneShotTrigger"
    private static let triggerParent = "OneShotTriggerParent"
    private static let triggerObjectID: UInt32 = 0x0801
    private static let triggerKey = PapyrusInstanceKey(
        reference: .plugin(name: PapyrusWorldFixture.pluginName, objectID: triggerObjectID),
        scriptName: trigger
    )
    private let scriptWorld = QuestlessScriptWorld()

    private static func objects() -> [PexObject] {
        PapyrusQuestFixture.objects(
            [
                PexFixture.runtimeObject(name: trigger, parent: triggerParent, states: []),
                PexFixture.runtimeObject(name: triggerParent, states: [])
            ],
            fragmentFunctions: [("Fragment_0", PapyrusWorldFixture.probeBody(note: "shutdown"))]
        )
    }

    private static func quest() throws -> Quest {
        try PapyrusQuestFixture.quest(fragments: [QuestFixture.Fragment(
            stage: PapyrusQuestFixture.shutDownStage,
            script: PapyrusQuestFixture.fragmentScript, function: "Fragment_0"
        )])
    }

    private static func entries() throws -> [RuntimeReferenceEntry] {
        try [PapyrusWorldFixture.referenceEntry(
            objectID: triggerObjectID, scripts: [VMADFixture.Script(trigger, properties: [])]
        )]
    }

    /// A session with a used trigger and a stopping quest whose shut-down fragment waits.
    private func savedSession() throws -> PapyrusWorldFixture.Session {
        let session = try PapyrusQuestFixture.session(
            quest: Self.quest(), objects: Self.objects(), entries: Self.entries()
        )
        PapyrusWorldFixture.drain(session.world)
        let handle = try #require(session.world.instancesByKey[Self.triggerKey])
        try #require(session.world.runtime.instance(for: handle)).activeState = "Done"
        try session.bridge.stopQuest(for: PapyrusQuestFixture.questKey)
        while
            session.world.lifecycle.callStates().fragmentEvents.isEmpty,
            try PapyrusQuestFixture.state(session).awaitsStop
        {
            session.bridge.questScripts.advancePhases()
        }
        return session
    }

    /// Loads what `saved` holds into a session that holds no script, as after a restart.
    /// The install has the scripts of `installed` only.
    private func load(
        _ saved: PapyrusWorldFixture.Session, installed: [PexObject]
    ) async throws -> PapyrusWorldFixture.Session {
        let live = try PapyrusQuestFixture.session(
            quest: Self.quest(), objects: [], attachQuests: false
        )
        let scripts = Dictionary(
            uniqueKeysWithValues: installed.map { (PapyrusRuntime.key($0.name), $0) }
        )
        let coordinator = ScriptCoordinator(
            world: scriptWorld, runtime: live.world, bridge: live.bridge
        ) { name in
            guard let object = scripts[PapyrusRuntime.key(name)] else {
                throw AssetLoadFailure(reason: "not installed")
            }
            return PexFixture.runtimeFile(objects: [object])
        }
        let instances = saved.world.lifecycle.instanceStates()
        let calls = saved.world.lifecycle.callStates()
        #expect(live.world.runtime.scripts.isEmpty)
        await coordinator.loadScripts(of: instances, calls: calls)
        live.worldState.restore(from: saved.worldState.snapshot())
        coordinator.restore(
            instances: instances, timers: saved.world.lifecycle.timerStates(), calls: calls
        )
        return live
    }

    @Test func aUsedTriggerStaysUsedAfterARestart() async throws {
        let live = try await load(savedSession(), installed: Self.objects())
        let handle = try #require(live.world.instancesByKey[Self.triggerKey])
        #expect(live.world.runtime.instance(for: handle)?.activeState == "Done")
        #expect(live.world.runtime.script(named: Self.triggerParent) != nil)
        #expect(live.world.firedOnInit.contains(Self.triggerKey))
        #expect(live.world.skips.counts[.unknownSaveScript] == nil)
    }

    @Test func aWaitingFragmentStillHoldsTheStopAfterARestart() async throws {
        let live = try await load(savedSession(), installed: Self.objects())
        live.bridge.questScripts.advancePhases()
        #expect(try PapyrusQuestFixture.state(live).awaitsStop)
        PapyrusWorldFixture.drain(live.world)
        #expect(live.dispatch.notes.contains("shutdown"))
        #expect(try !PapyrusQuestFixture.state(live).awaitsStop)
    }

    /// A removed mod: its state is counted and skipped, and the rest loads.
    @Test func aScriptThatIsNotInstalledIsReportedAndSkipped() async throws {
        let live = try await load(
            savedSession(), installed: Self.objects().filter { $0.name != Self.trigger }
        )
        #expect(live.world.instancesByKey[Self.triggerKey] == nil)
        #expect(live.world.skips.counts[.unknownSaveScript] == 1)
        #expect(live.world.unresolvableScripts.contains(PapyrusRuntime.key(Self.trigger)))
        #expect(!live.world.questInstanceKeys.isEmpty)
        #expect(live.world.lifecycle.callStates().fragmentEvents.count == 1)
    }

    /// A script that the session already holds keeps its place, and no VM reads nothing.
    @Test func aScriptThatIsLoadedIsNotReplaced() async throws {
        let saved = try savedSession()
        let coordinator = ScriptCoordinator(
            world: scriptWorld, runtime: saved.world, bridge: saved.bridge
        ) { _ in PexFixture.runtimeFile(objects: Self.replacements) }
        let before = saved.world.runtime.scripts[PapyrusRuntime.key(Self.trigger)]
        await coordinator.loadScripts(of: saved.world.lifecycle.instanceStates(), calls: .empty)
        #expect(saved.world.runtime.scripts[PapyrusRuntime.key(Self.trigger)] == before)
        await ScriptCoordinator(world: scriptWorld).loadScripts(of: [], calls: .empty)
    }

    nonisolated private static let replacements = [
        PexFixture.runtimeObject(name: "OneShotTrigger", parent: "Other", states: [])
    ]
}
