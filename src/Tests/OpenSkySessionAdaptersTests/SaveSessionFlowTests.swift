// Saving, loading, autosaves, and the save contents read the clock and the records through
// their ports.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyQuestsInterface
import OpenSkySaveInterface
import OpenSkyScriptingInterface
@testable import OpenSkySessionAdapters
import OpenSkySessionInterface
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
        #expect(host.fakeEffectsWorld.removeWeatherEffectsCallCount == 1)
    }

    @Test func aPauseAutosaveReadsTheClock() {
        let saves = saves()
        saves.autosave(.pause)
        #expect(host.fakeRuntimeStateWorld.saveSessionCalls.isEmpty)
    }

    @Test func leavingTheAppSavesOnceForTheMomentItStopped() async {
        let saves = saves()
        await saves.saveBeforeSuspension(stoppedAt: Self.start)
        #expect(host.fakeRuntimeStateWorld.saveSessionCalls.map(\.slot) == ["Autosave1"])
        await saves.saveBeforeSuspension(stoppedAt: Self.start)
        #expect(host.fakeRuntimeStateWorld.saveSessionCalls.count == 1)
        await saves.saveBeforeSuspension(stoppedAt: Self.start.addingTimeInterval(1))
        #expect(host.fakeRuntimeStateWorld.saveSessionCalls.count == 2)
    }

    @Test func leavingTheAppDoesNotSaveWhileAMenuForbidsIt() async {
        host.fakeMenuMode.stack.push(.inventoryMenu)
        await saves().saveBeforeSuspension(stoppedAt: Self.start)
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

    /// The save names the weather by plugin, and the session by its own form IDs.
    @Test func theWeatherGoesIntoTheSaveAndBack() throws {
        let contents = RuntimeStateWorldAdapter(game: host, now: { Self.start }).saveContents
        let key = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x81A)
        var saved = SavedWeather(
            weather: FormID(0x81A), age: 1.5, progress: 0.5, isAccelerated: true
        )
        saved.previous = FormID(0x81A)
        contents.loadWeather(saved.mapped { _ in key })
        #expect(contents.savedWeather() == nil)

        let session = FakeGameSessionPort()
        let weather = FakeWeatherSystemPort()
        weather.savedWeatherResult = saved
        session.weather = weather
        host.gameSession = session
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.referenceKeyResult = key
        bridge.localFormIDResult = FormID(0x81A)
        host.fakeScripts.bridge = bridge
        let written = try #require(contents.savedWeather())
        #expect(written == saved.mapped { _ in key })
        contents.loadWeather(nil)
        contents.loadWeather(written)
        #expect(weather.loadWeatherCalls == [saved])
    }

    @Test func aLoadHandsTheRunningStateBackAndClearsIt() throws {
        let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_3BBD)
        host.fakeWorldState.sortedDirtyKeysResult = [actor]
        host.fakeWorldState.componentResult = nil
        RuntimeStateRunningStateSave.restore(into: host)
        #expect(host.fakeDialogue.endCommentWaitCallCount == 1)
        let graphs = try #require(host.actorGraphWorld.graphs as? FakeActorGraphPort)
        let player = try #require(host.player as? FakePlayerPort)
        #expect(graphs.saveLoadedCallCount == 1 && player.saveLoadedCallCount == 1)
        #expect(graphs.restoreGraphsCalls == [[:]] && player.restoreGraphsCalls == [nil])
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        #expect(idles.restoreIdlePlaysCalls == [[:]])
        #expect(host.fakeStoryManager.social.restoreCalls.count == 1)
        #expect(host.fakeNodeControllers.restoreSequencesCalls == [[:]])
        // No bridge runs here, so the moves stay in the store.
        #expect(host.fakeWorldState.componentCalls == [actor, actor, actor, actor, actor])
    }

    /// A quick load works in a cart too, and the riders of the loaded game keep their places.
    @Test func aLoadEndsTheRidesOfTheReplacedGame() {
        RuntimeStateWorldAdapter(game: host, now: { Self.start }).sessionLoad.dropOldMotion()
        #expect(host.fakeMountWorld.endRidesCallCount == 1)
    }

    /// A save without the mark of the start-game pass does not count as a new game.
    @Test func aLoadedSaveCountsAsAfterTheStartGamePass() {
        let store = host.fakeWorldState
        store.componentResult = nil
        RuntimeStateRunningStateSave.markStartGamePass(in: store)
        let marked = store.setCalls.last?.component as? StoryManagerState
        #expect(marked?.isNewGamePassDone == true)
        store.componentResult = StoryManagerState()
        RuntimeStateRunningStateSave.markStartGamePass(in: store)
        #expect(store.setCalls.count == 1)
    }

    /// Only a dead actor keeps the goo or ash stage a script gave it.
    @Test func aLoadTakesTheCriticalStageOffALivingActor() {
        let store = host.fakeWorldState
        let actor = ReferenceKey.generated(1)
        store.sortedDirtyKeysResult = [actor]
        let stage = [ScriptedStateName.criticalStage: Float(3)]
        func load(_ state: ScriptedReferenceState, _ others: WorldStateComponentValue...) {
            var delta = ReferenceStateDelta()
            ([state.erased] + others).forEach { delta.set($0) }
            store.deltaResult = delta
            RuntimeStateRunningStateSave.clearCriticalStages(in: store)
        }
        load(ScriptedReferenceState(values: stage), ActorDeathState.justDied.erased)
        #expect(store.setCalls.isEmpty)
        #expect(store.resetKindForCalls.isEmpty)
        load(ScriptedReferenceState(values: stage))
        #expect(store.resetKindForCalls.map(\.kind) == [ScriptedReferenceState.componentKind])
        load(ScriptedReferenceState(flags: ["ghost": true], values: stage))
        let kept = store.setCalls.last?.component as? ScriptedReferenceState
        #expect(kept == ScriptedReferenceState(flags: ["ghost": true]))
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
