import Foundation

// The menu world applies settings and script menu calls; the screens and loading parts read state.

import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyLoading
@testable import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct MenuWorldScreensTests {
    private let host = MenuHost()
    private static let marker = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x31)

    @Test func audioSettingsReachTheAudioPort() {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        menus.settingsApply.applyAudioEnabled(false)
        menus.settingsApply.applyMasterVolume(0.5)
        menus.settingsApply.applyCategoryVolume(0.2, soundCategoryKey: "AudioCategoryMUS")
        #expect(!host.fakeAudio.audioEnabled)
        #expect(host.fakeAudio.audioMasterVolume == 0.5)
        #expect(host.fakeAudio.setCategoryMenuValueCalls.map(\.categoryKey) == ["AudioCategoryMUS"])
    }

    /// The audio page lists the loaded categories that show in the menu, by their `FULL`.
    @Test func theAudioPageListsTheMenuCategories() throws {
        var flags = Data()
        flags.appendUInt32(2)
        var unam = Data()
        unam.appendUInt16(0x7FFF)
        let category = ESMFixture.record(
            "SNCT",
            formID: 0x300,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Bells"))
                + ESMFixture.field("FULL", ESMFixture.zstring("$Bells"))
                + ESMFixture.field("FNAM", flags) + ESMFixture.field("UNAM", unam)
        )
        let records = FakeMenuRecords()
        records.soundStore = try SoundRecordStore(file: ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("SNCT", contents: category)
        ))
        host.menuRecords = records
        host.localizedStringsLoader = {
            LocalizedStrings(vfs: InMemoryFileSource(files: [:]), pluginName: "Base.esm")
        }
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        let rows = menus.settingsApply.audioMenuCategories
        #expect(rows.map(\.key) == ["Bells"])
        #expect(rows.map(\.title) == ["$Bells"])
        host.menuRecords = nil
        #expect(menus.settingsApply.audioMenuCategories.isEmpty)
    }

    @Test func aSkillsMenuQuestionGoesToTheMessageBox() {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        menus.skillsRace.askSkillsMenuQuestion("Unlock this perk?", buttons: ["Yes", "No"]) { _ in }
        #expect(host.fakeMessages.presentChoicesCalls.map(\.text) == ["Unlock this perk?"])
        #expect(host.fakeMessages.presentChoicesCalls.map(\.buttons) == [["Yes", "No"]])
    }

    @Test func mapCallsGoThroughTheMapMenu() {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        host.fakeMapMenu.selectResult = true
        host.fakeMapMenu.canTravelResult = true
        #expect(menus.fastTravel(to: Self.marker))
        #expect(menus.canFastTravel(to: Self.marker))
        menus.setFastTravelEnabled(true)
        #expect(menus.isFastTravelEnabled)
        menus.addToMap(Self.marker, allowFastTravel: true)
        menus.setHUDCartMode(true)
        menus.showRaceMenu(limited: true)
        #expect(host.fakeMapMenu.travelToSelectedCallCount == 1)
        #expect(host.fakeMapMenu.addToMapCalls.map(\.key) == [Self.marker])
        #expect(host.fakeHud.setCartModeCalls == [true])
        #expect(host.fakeRaceMenu.openCalls == [true])
    }

    @Test func anUnselectableMarkerIsNotTravelledTo() {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        #expect(!menus.fastTravel(to: Self.marker))
        #expect(host.fakeMapMenu.travelToSelectedCallCount == 0)
    }

    @Test func withoutARendererTheTitleBackdropPlacesNothing() {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        menus.showTitleBackdrop(true)
        menus.refreshTitleBackdrop()
        host.fakeLoadingScreens.isCovering = true
        menus.refreshTitleBackdrop()
        #expect(menus.titleBackdrop.isWanted)
        #expect(!menus.titleBackdrop.isPlaced)
    }

    @Test func aBackdropWithoutItsFilesIsTheLoadingScenesDarkScreen() throws {
        let renderer = try #require(FakeRendererPort())
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        menus.showTitleBackdrop(true)
        host.renderer = renderer
        host.fakeLoadingScreens.isCovering = true
        menus.refreshTitleBackdrop()
        #expect(renderer.loadingCovers.isEmpty)
        host.fakeLoadingScreens.isCovering = false
        menus.refreshTitleBackdrop()
        host.menuRecords = FakeMenuRecords()
        menus.showTitleBackdrop(true)
        menus.refreshTitleBackdrop()
        #expect(menus.titleBackdrop.isPlaced)
        #expect(renderer.loadingCovers.count == 2)
        for cover in renderer.loadingCovers {
            #expect(cover.placements?.isEmpty == true)
            #expect(cover.pointLightCount == LoadingScreenScene.lights.count)
            #expect(cover.hasLighting)
        }
        host.fakeLoadingScreens.isCovering = true
        menus.showTitleBackdrop(false)
        #expect(renderer.loadingCovers.count == 2, "the loading screen's scene stays")
        host.fakeLoadingScreens.isCovering = false
        menus.showTitleBackdrop(false)
        #expect(renderer.loadingCovers.last?.placements == nil)
        #expect(!menus.titleBackdrop.isPlaced)
    }

    @Test func theEmptyBackdropLooksThroughTheLoadingScreenCamera() {
        let camera = MenuTitleBackdrop.emptyScene.camera
        #expect(camera?.view.position == LoadingScreenScene.cameraBase)
        #expect(camera?.horizontalFieldOfView == LoadingScreenScene.horizontalFieldOfView(
            LoadingScreenScene.defaultFieldOfView
        ))
    }

    @Test func anActorWithoutRecordsKeepsItsRace() {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        #expect(!menus.setRace(of: Self.actor, to: FormID(0x13746)))
        #expect(menus.race(of: Self.actor) == nil)
        #expect(menus.race(of: .player) == nil)
        #expect(menus.sex(ofBase: FormID(0x40)) == nil)
    }

    @Test func aSleepRefusalComesFromTheCrimePort() {
        let screens = MenuScreensWorldAdapter(game: host)
        host.fakeCombat.combatLoopSnapshotValue = .unavailable
        host.fakeCrime.isPlayerPursued = true
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<RestText>.vanilla
        #expect(screens.restRefusal(sleeping: true, bed: nil) != nil)
        host.fakeCrime.isPlayerPursued = false
        #expect(screens.restRefusal(sleeping: false, bed: nil) == nil)
        #expect(screens.gameDateText == nil)
        screens.passTime(hours: 2, sleeping: true)
        #expect(host.fakeScripts.reportSleepStopCalls.isEmpty)
    }

    /// A bed another actor holds refuses with its own text.
    @Test func aBedInUseRefusesTheRest() throws {
        let screens = MenuScreensWorldAdapter(game: host)
        host.fakeCombat.combatLoopSnapshotValue = .unavailable
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<RestText>.vanilla
        host.fakeStreamer.referenceEntryFormIDResult = try PackageRuntimeFixture.residentActor(
            0x31, base: 0x32
        )
        host.fakeCrime.ownershipVerdictResult = .unowned
        let ledger = FakeFurnitureSeatLedgerPort()
        ledger.holdersResult = [0: Self.actor]
        host.fakeFurniture.ledger = ledger
        #expect(screens.restRefusal(sleeping: true, bed: FormID(0x31))
            == RestText.bedInUse.fallback)
    }

    @Test func restingCountsItsHoursOnTheJournal() {
        let screens = MenuScreensWorldAdapter(game: host)
        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock()
        session.gameTimeValue = RendererGameTime()
        host.gameSession = session
        screens.passTime(hours: 3, sleeping: true)
        #expect(session.fadeToBlackCalls.isEmpty, "the agent's rest has no fade")
        #expect(session.updateWeatherCalls.count == 3 * RestTimeSteps.perHour)
        screens.passTime(hours: 2, sleeping: false)
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.name) == [
            "Hours Slept", "Hours Waiting"
        ])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.amount) == [3, 2])
        #expect(host.fakePackages.beginRestCallCount == 2)
        #expect(host.fakePackages.passRestStepCalls == Array(
            repeating: RestTimeSteps.stepSeconds, count: 5 * RestTimeSteps.perHour
        ))
        #expect(host.fakePackages.endRestCallCount == 2)
    }

    /// Script updates wait for the end; only a sleep fades and reports itself.
    @Test func aSleepFadesAndReportsItsWishedEnd() {
        let screens = MenuScreensWorldAdapter(game: host)
        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock()
        session.gameTimeValue = RendererGameTime()
        host.gameSession = session
        screens.beginRest(hours: 24, sleeping: true)
        #expect(session.fadeToBlackCalls.map(\.length) == [FadeOverlayTimes.sleep])
        let start = host.fakeScripts.reportSleepStartCalls.first
        #expect(start.map { abs($0.end - $0.start - 1) < 1e-3 } == true)
        #expect(host.fakeSaveGames.autosaveCalls == [.rest])
        screens.passRestStep()
        #expect(session.updateWeatherCalls == [0])
        #expect(host.fakeScripts.advanceRestStepCallCount == 0)
        screens.endRest(hoursPassed: 0, sleeping: true, interrupted: true)
        #expect(host.fakeScripts.advanceRestStepCallCount == 1)
        #expect(host.fakeScripts.reportSleepStopCalls == [true])
        #expect(session.fadeFromBlackCalls.map(\.length) == [FadeOverlayTimes.sleep])
        screens.beginRest(hours: 1, sleeping: false)
        screens.endRest(hoursPassed: 1, sleeping: false, interrupted: false)
        #expect(session.fadeToBlackCalls.count == 1)
        #expect(host.fakeScripts.reportSleepStartCalls.count == 1)
        #expect(host.fakeSaveGames.autosaveCalls == [.rest, .wait])
    }

    @Test func guidesReadMessagesAndTrainers() {
        let screens = MenuScreensWorldAdapter(game: host)
        host.fakeMessageWorld.messageEditorIDs = ["HelpCombatLong", "Other"]
        #expect(screens.guides.helpTopicEditorIDs == ["HelpCombatLong"])
        #expect(screens.guides.helpTopic("HelpCombatLong") == nil)
        #expect(screens.guides.nearestTrainer == nil)
        #expect(screens.guides.train(with: Self.actor) == "No trainer")
        #expect(screens.guides.mapScreenPoint(.zero) == nil)
        screens.showHUDNotification("Rested")
        #expect(host.fakeHud.showNotificationCalls == ["Rested"])
    }

    @Test func theLoadingCoverStartsAndTakesADragAndTheStick() {
        let loading = LoadingScreenWorldAdapter(
            game: host,
            clock: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        loading.coverSessionStart()
        #expect(host.fakeLoadingScreens.beginFirstLoadCalls.count == 1)
        loading.coverMove(to: .zero)
        #expect(host.fakeLoadingScreens.beginCalls.count == 1)
        loading.route(.move(.left))
        loading.route(.move(.up))
        loading.route(.release(.left))
        #expect(host.fakeLoadingScreens.setStickCalls == [[-1, 0], [-1, 1], [0, 1]])
        loading.route(.pointer(deltaX: 4, deltaY: 2))
        #expect(host.fakeLoadingScreens.dragCalls.isEmpty, "no drag without the button")
        loading.route(.button(.accept))
        loading.route(.pointer(deltaX: 4, deltaY: 2))
        loading.route(MenuPointerEvent(.released, location: .zero, viewSize: .zero))
        loading.route(.pointer(deltaX: 4, deltaY: 2))
        #expect(host.fakeLoadingScreens.dragCalls == [[4, 2]])
    }

    @Test func pausingTheLoadingCoverPresentsItsMenu() {
        let loading = LoadingScreenWorldAdapter(
            game: host,
            clock: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        loading.setLoadingPaused(true)
        loading.setLoadingPaused(false)
        #expect(host.fakeMenuMode.presentCalls.count == 1)
        #expect(host.fakeMenuMode.dismissCalls.count == 1)
        loading.presentLoadingCover(nil)
        #expect(loading.presentationRecords == nil)
        #expect(!loading.isMovieLoaded)
    }

    @Test func teleportsCoverAndReportFailures() {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        #expect(throws: AgentFailure.self) {
            try menus.newGame.startNewGame(LaunchNewGame(start: .normal))
        }
        #expect(host.fakeLoadingScreens.beginLoadCalls.isEmpty)
        menus.teleports.abandonNewGameCover()
        #expect(!host.fakeStreamer.isHeld)
    }
}
