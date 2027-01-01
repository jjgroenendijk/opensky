import Foundation

// The map, message, movie, perk activation, and survival worlds forward to their ports.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct MapMessageWorldTests {
    private let host = MenuHost()
    private static let target = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    @Test func withoutRecordsTheMapIsEmpty() {
        let map = MapWorldAdapter(game: host)
        #expect(map.records == nil)
        #expect(map.mapWorldspace == nil)
        #expect(map.mapMarkerSites().isEmpty)
        #expect(map.mapMarkerWorldspaces.isEmpty)
        #expect(map.worldMapLimits == nil)
        #expect(map.mapWorldspaceName == nil)
        #expect(map.playerPosition == nil)
        #expect(map.text(nil) == nil)
        #expect(map.quests.questTargets.isEmpty)
    }

    @Test func mapNoticesReachTheHUDAndMessages() {
        let map = MapWorldAdapter(game: host)
        map.showNotification("Discovered")
        map.showQuestMarkers([QuestCompassTarget(reference: .player, position: .one, isDoor: true)])
        map.showPlayerSetMarker(.zero)
        map.incrementStat("Locations Discovered")
        map.ask("Travel?", buttons: ["Yes", "No"]) { _ in }
        #expect(host.fakeHud.showNotificationCalls == ["Discovered"])
        #expect(host.fakeHud.updateQuestTargetsCalls == [[QuestCompassTarget(
            reference: .player, position: .one,
            isDoor: true
        )]])
        #expect(host.fakeHud.updatePlayerSetMarkerCalls == [.zero])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.name) == ["Locations Discovered"])
        #expect(host.fakeMessages.presentChoicesCalls.map(\.buttons) == [["Yes", "No"]])
    }

    @Test func theMapViewIsKeptUntilCleared() {
        let map = MapWorldAdapter(game: host)
        host.fakeStreamer.areaBounds = LoadedAreaBounds()
        map.setMapView(eye: .one, lookAt: .zero, orthographicWidth: 4000)
        #expect(map.mapViewPose?.orthographicWidth == 4000)
        #expect(map.localMapBounds == nil)
        map.clearMapView()
        #expect(map.mapViewPose == nil)
        map.playerSetMarker = nil
        #expect(host.fakeWorldState.resetKindForCalls.map(\.key) == [.player])
    }

    /// The fixed bodies' box grows by 2000 units on each horizontal side.
    @Test func theLocalMapTakesTheLandOutdoorsAndTheFixedBodiesIndoors() {
        let map = MapWorldAdapter(game: host)
        var boxes = LoadedAreaBounds()
        boxes.measure(.init(worldspace: "Tamriel", cell: nil), cells: [.init(
            land: ModelBounds(min: SIMD3(-8192, -8192, 0), max: SIMD3(8192, 8192, 9000)),
            fixedBodies: ModelBounds(min: SIMD3(0, 0, 0), max: SIMD3(600, 400, 300))
        )])
        host.fakeStreamer.areaBounds = boxes
        #expect(map.localMapBounds?.max == SIMD3(8192, 8192, 9000))
        host.fakeStreamer.isInterior = true
        #expect(map.localMapBounds?.min == SIMD3(-2000, -2000, 0))
        #expect(map.localMapBounds?.max == SIMD3(2600, 2400, 300))
    }

    /// Its fixed bodies count, but nothing grows. Fixed dimensions (0x40) hide the land.
    @Test func aWorldWithoutLandscapeTakesItsFixedBodies() throws {
        let world = ESMFixture.recordBytes("WRLD", formID: 0x3C, fields: [
            ("EDID", ESMFixture.zstring("Sovngarde")), ("DATA", ESMFixture.u8(0x50))
        ])
        let records = FakeMenuRecords()
        records.menuRecords = try MenuRecordData(
            loadOrder: LoadOrderPlugins([(
                "Skyrim.esm",
                ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup("WRLD", contents: world))
            )]),
            settings: GameSettingStore(plugins: [])
        )
        host.menuRecords = records
        host.fakeStreamer.worldspaceEditorID = "Sovngarde"
        let box = ModelBounds(min: .zero, max: .one)
        var boxes = LoadedAreaBounds()
        boxes.measure(
            .init(worldspace: "Sovngarde", cell: nil), cells: [.init(land: nil, fixedBodies: box)]
        )
        host.fakeStreamer.areaBounds = boxes
        let map = MapWorldAdapter(game: host)
        #expect(map.localMapBounds?.max == .one)
        let session = FakeGameSessionPort()
        host.gameSession = session
        map.setLocalMapLook(LocalMapLook(fog: nil))
        #expect(session.localMapLook?.hidesLand == true)
        host.fakeStreamer.isInterior = true
        map.setLocalMapLook(LocalMapLook(fog: nil))
        #expect(session.localMapLook?.hidesLand == false)
    }

    @Test func withoutASessionTravelIsRefused() {
        let map = MapWorldAdapter(game: host)
        host.fakeCombat.combatLoopSnapshotValue = .unavailable
        host.fakeCrime.isPlayerPursued = true
        let context = map.travelContext.fastTravelContext
        #expect(context.alarmed)
        #expect(!context.inAir)
    }

    @Test func messagesWithoutRecordsAreNotBuilt() {
        let messages = MessageWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        #expect(messages.buildMessage(Self.target, arguments: []) == nil)
        #expect(messages.messageEditorIDs.isEmpty)
        #expect(messages.messageKey(editorID: "Help") == nil)
        messages.showHUDNotification("Saved")
        messages.setHUDHelpMessage("Press E")
        messages.answerMessage(token: 1, buttonIndex: 0)
        #expect(host.fakeHud.showNotificationCalls == ["Saved"])
        #expect(host.fakeHud.setHelpMessageCalls == ["Press E"])
    }

    @Test func helpRecordsAreStoredOnThePlayer() {
        let messages = MessageWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        #expect(messages.helpMessageRecords.isEmpty)
        messages.helpMessageRecords = [:]
        #expect(host.fakeWorldState.setCalls.map(\.key) == [.player])
    }

    @Test func aCameraShakeStartsFromTheSourceAnchor() {
        let messages = MessageWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        host.fakeCinematicWorld.anchorPositionResult = .one
        host.fakeCinematicCamera.startShakeResult = true
        #expect(messages.cameraEffects.shakeCamera(source: Self.target, strength: 1, duration: 2))
        #expect(host.fakeCinematicWorld.anchorPositionCalls == [Self.target])
        #expect(!messages.cameraEffects.forceCameraMode(firstPerson: true))
        #expect(messages.cameraEffects.viewCamera == nil)
    }

    @Test func aRefusedStartupLogoStillContinues() {
        let movies = MovieWorldAdapter(game: host)
        var continued = false
        movies.playStartupLogo { continued = true }
        #expect(continued)
        #expect(host.fakeMovies.playCalls.map(\.fileName) == [MovieWorldAdapter.startupLogo])
        movies.endMovieSound()
        #expect(movies.movieFiles == nil)
    }

    @Test func perkActivationForwardsToStreamerAndPerks() {
        let perks = PerkActivationWorldAdapter(game: host, stage: nil)
        host.fakePerks.choicesResult = []
        #expect(perks.activateChoices(on: Self.target).isEmpty)
        #expect(host.fakePerks.choicesCalls.count == 1)
        #expect(perks.crosshairTarget == nil)
        host.fakeMapWorld.textValueKindResult = "Pick"
        #expect(perks.text(LString.inline("Pick")) == "Pick")
    }

    @Test func survivalGlobalsGoThroughTheRuntimeState() {
        let survival = SurvivalModeWorldAdapter(runtimeState: host.fakeRuntimeState)
        survival.setSurvivalGlobal(1, editorID: "Survival_ModeToggle")
        #expect(host.fakeRuntimeState.setGlobalValueCalls
            .map(\.editorID) == ["Survival_ModeToggle"])
    }
}
