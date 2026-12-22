// Saving, loading, autosaves, and the save contents read the clock and the records through
// their ports.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkySaveInterface
import OpenSkyScriptingInterface
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct SaveSessionFlowTests {
    private let host = SessionHost()
    private static let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func saves() -> SaveGameWorldAdapter {
        host.fakeMenuWorld.playerNameAndRace = (name: "Lydia", race: "Nord")
        host.fakePlayerSettings.store = PlayerSettingsStore(persistence: nil)
        return SaveGameWorldAdapter(game: host, now: { Self.start })
    }

    @Test func aSaveNamesItsSlotAndStampsTheClock() async throws {
        let saves = saves()
        let name = try await saves.saveGame(slot: nil)
        #expect(name == "Save 1")
        #expect(saves.lastSaveDate == Self.start)
        #expect(host.fakeRuntimeStateWorld.saveSessionCalls.map(\.slot) == ["Save 1"])
    }

    @Test func aLoadReadsTheSlotAndRestartsThePlayClock() async throws {
        let saves = saves()
        try await saves.loadGame(slot: "Save 1")
        #expect(saves.lastSaveDate == Self.start)
        #expect(host.fakeRuntimeStateWorld.loadSessionSlotChecksLoadOrderCalls.map(\.slot)
            == ["Save 1"])
    }

    @Test func aPauseAutosaveReadsTheClock() {
        let saves = saves()
        saves.autosave(.pause)
        #expect(host.fakeRuntimeStateWorld.saveSessionCalls.isEmpty)
    }

    @Test func conditionDataAndSaveContentsReadThePorts() {
        let world = RuntimeStateWorldAdapter(game: host, now: { Self.start })
        host.fakeStreamer.residents.residentReferencePlacesResult = ReferencePlaces()
        let data = world.core.conditionData()
        #expect(data.formLists == nil)
        host.fakeWorldState.snapshotResult = .empty
        let contents = world.saveContents.sessionContents(summary: nil, thumbnail: nil)
        #expect(contents.metadata.creationTimestamp == UInt64(Self.start.timeIntervalSince1970))
    }

    @Test func aLoadHandsTheRunningStateBackAndClearsIt() throws {
        let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_3BBD)
        host.fakeWorldState.sortedDirtyKeysResult = [actor]
        host.fakeWorldState.componentResult = nil
        RuntimeStateRunningStateSave.restore(into: host)
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        #expect(idles.restoreIdlePlaysCalls == [[:]])
        #expect(host.fakeStoryManager.social.restoreCalls.count == 1)
        // No bridge runs here, so the moves stay in the store.
        #expect(host.fakeWorldState.componentCalls == [actor, actor, actor, actor])
    }

    /// Only a dead actor keeps the goo or ash stage a script gave it.
    @Test func aLoadTakesTheCriticalStageOffALivingActor() {
        let store = WorldStateStore()
        let living = ReferenceKey.generated(1)
        let flagged = ReferenceKey.generated(2)
        let dead = ReferenceKey.generated(3)
        let stage = [ScriptedStateName.criticalStage: Float(3)]
        store.set(ScriptedReferenceState(values: stage), for: living)
        store.set(ScriptedReferenceState(flags: ["ghost": true], values: stage), for: flagged)
        store.set(ScriptedReferenceState(values: stage), for: dead)
        store.set(ActorDeathState.justDied, for: dead)
        RuntimeStateRunningStateSave.clearCriticalStages(in: store)
        func state(_ key: ReferenceKey) -> ScriptedReferenceState? {
            store.component(ScriptedReferenceState.self, for: key)
        }
        #expect(state(living) == nil)
        #expect(state(flagged) == ScriptedReferenceState(flags: ["ghost": true]))
        #expect(state(dead)?.value(ScriptedStateName.criticalStage) == 3)
    }

    /// A save notes the scene clock, and a load moves the start times to the new clock.
    @Test func theSceneClockGoesIntoTheSaveAndBack() throws {
        let key = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0004_0000)
        let store = host.fakeWorldState
        store.sortedDirtyKeysResult = [key]
        store.componentResult = SceneRuntimeState(
            running: [SceneActionProgress(action: 0, startedAt: 10, duration: 4)]
        )
        RuntimeStateRunningStateSave.markSceneClock(12, in: store)
        let saved = try #require(store.setCalls.last?.component as? SceneRuntimeState)
        #expect(saved.savedAt == 12)
        store.componentResult = saved
        RuntimeStateRunningStateSave.rebaseScenes(to: 2, in: store)
        let loaded = try #require(store.setCalls.last?.component as? SceneRuntimeState)
        #expect(loaded.running.map(\.startedAt) == [0])
    }
}
