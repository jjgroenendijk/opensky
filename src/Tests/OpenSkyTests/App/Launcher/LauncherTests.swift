// The launcher's registry ids, its page cache, its Play button, the start
// options, the new game options, Continue, the load readout, and the install check on
// Settings. The unit test host withholds the install, so play stays disabled here.

import AppKit
@testable import OpenSky
import OpenSkyCells
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyReference
import OpenSkySave
import OpenSkyWorld
import OpenSkyWorldInterface
import Testing

@MainActor
struct LauncherTests {
    final class RecordingActions: LauncherActions {
        var plays: [LaunchStart] = []
        var continued: [String] = []
        var folderChanges = 0
        var cancels = 0
        var benchmarks: [BenchmarkRequest] = []

        func play(from start: LaunchStart) {
            plays.append(start)
        }

        func continueGame(slot: String) {
            continued.append(slot)
        }

        func gameFolderDidChange() {
            folderChanges += 1
        }

        func cancelLoad() {
            cancels += 1
        }

        func runBenchmark(_ request: BenchmarkRequest) {
            benchmarks.append(request)
        }

        func referenceView() -> ReferenceView? {
            nil
        }

        func followReference(_: ReferenceView) -> Bool {
            false
        }

        func placeNextGameWindow(contentRect _: CGRect) {}

        func captureWorld(to _: URL, width _: Int, height _: Int) throws {}

        let referenceSession = ReferenceGameSession()
    }

    @Test func registryIdsArePinned() {
        #expect(LauncherRegistry.pages.map(\.sidebarIdentifier) == [
            "LauncherPage-launch", "LauncherPage-assetOptimisation", "LauncherPage-graphics",
            "LauncherPage-benchmark", "LauncherPage-diagnostics", "LauncherPage-reference",
            "LauncherPage-settings"
        ])
        #expect(LauncherRegistry.page(id: LauncherRegistry.defaultPageID) != nil)
    }

    @Test func launcherOpensOnTheLaunchPageAndCachesPages() {
        let actions = RecordingActions()
        let launcher = LauncherViewController(actions: actions)
        launcher.loadViewIfNeeded()
        #expect(launcher.currentPageID == "launch")
        launcher.showPage(id: "settings")
        #expect(launcher.currentPageID == "settings")
        launcher.showPage(id: "diagnostics")
        #expect(launcher.currentPageID == "diagnostics")
        launcher.showPage(id: "launch")
        #expect(launcher.currentPageID == "launch")
    }

    @Test func benchmarkPageRunsTheChosenPresetWithItsOptions() throws {
        let actions = RecordingActions()
        let page = BenchmarkPageViewController(context: LauncherContext(actions: actions))
        page.loadViewIfNeeded()
        try page.presetControl
            .selectItem(at: #require(BenchmarkPreset.allCases.firstIndex(of: .quick)))
        page.overlayControl.state = .off
        page.loadPassesControl.state = .off
        page.screenshotsControl.state = .on
        #expect(page.selectedDisplay == .fullScreen)
        #expect(page.soundControl.state == .off)
        #expect(!page.resolutionControl.isEnabled)
        page.displayControl.selectItem(withTitle: BenchmarkDisplay.hidden.title)
        page.displayControl.sendAction(page.displayControl.action, to: page.displayControl.target)
        #expect(page.resolutionControl.isEnabled)
        page.resolutionControl.selectItem(withTitle: "2560 x 1440")
        page.soundControl.state = .on
        let run = try #require(button("BenchmarkRunControl", in: page.view))
        run.performClick(nil)
        let request = try #require(actions.benchmarks.first)
        #expect(request.preset == .quick)
        #expect(!request.overlay)
        #expect(!request.loadPasses)
        #expect(request.screenshots)
        #expect(request.display == .hidden)
        #expect(!request.muted)
        #expect(request.frameSize == BenchmarkFrameSize(width: 2560, height: 1440))
        #expect(page.displayControl.accessibilityIdentifier() == "BenchmarkDisplayControl")
        #expect(page.presetControl.accessibilityIdentifier() == "BenchmarkPresetControl")
        #expect(page.overlayControl.accessibilityIdentifier() == "BenchmarkOverlayControl")
        #expect(page.resultLabel.accessibilityIdentifier() == "BenchmarkResultStatsLabel")
    }

    @Test func playFollowsTheGameFolder() throws {
        let actions = RecordingActions()
        let page = LaunchPageViewController(context: LauncherContext(actions: actions))
        page.loadViewIfNeeded()
        let status = GameFolderStatus()
        let play = try #require(button("LaunchPlayControl", in: page.view))
        #expect(play.isEnabled == status.isFound)
        #expect(find("LaunchPlaySummaryStatsLabel", in: page.view) != nil)
        #expect(find("LauncherSettingsLinkControl", in: page.view) != nil)
        #expect(find("LauncherChooseGameFolderControl", in: page.view) == nil)
    }

    @Test func loadPanelReplacesThePlayButtonUntilTheLoadEnds() throws {
        let actions = RecordingActions()
        let page = LaunchPageViewController(context: LauncherContext(actions: actions))
        page.loadViewIfNeeded()
        let play = try #require(button("LaunchPlayControl", in: page.view))
        let bar = try #require(find("LauncherLoadProgressIndicator", in: page.view))
        #expect(bar.isHiddenOrHasHiddenAncestor)

        var timeline = WorldLoadTimeline()
        timeline.apply(WorldLoadEvent(stage: .packages, kind: .started))
        timeline.apply(WorldLoadEvent(stage: .dialogue, kind: .finished(.milliseconds(1400))))
        page.showLoad(timeline, elapsed: .milliseconds(2000))

        #expect(play.isHiddenOrHasHiddenAncestor)
        #expect((bar as? NSProgressIndicator)?.doubleValue == timeline.fraction)
        let status = try #require(
            find("LauncherLoadStatusStatsLabel", in: page.view) as? NSTextField
        )
        #expect(status.stringValue.hasSuffix("2.00 s — AI packages"))
        #expect(find("LauncherLoadStageList", in: page.view) != nil)
        let dialogue = try #require(find("LauncherLoadStage-dialogue", in: page.view))
        #expect(dialogue.accessibilityValue() as? String == "1.40 s")

        try #require(button("LauncherCancelLoadControl", in: page.view)).performClick(nil)
        #expect(actions.cancels == 1)

        page.endLoad()
        #expect(!play.isHiddenOrHasHiddenAncestor)
        #expect(bar.isHiddenOrHasHiddenAncestor)
    }

    @Test func settingsShowsTheInstallCheck() throws {
        let page = SettingsViewController()
        page.loadViewIfNeeded()
        var summary = GameInstallSummary()
        summary.archives = 2
        summary.problems = [GameInstallProblem(
            kind: .missingMaster, subject: "Update.esm", message: "Update.esm is missing",
            fix: "Verify the game files in Steam"
        )]
        page.show(summary)
        let problems = try #require(
            find("SettingsInstallProblemsStatsLabel", in: page.view) as? NSTextField
        )
        #expect(problems.stringValue
            == "Problem: Update.esm is missing. Verify the game files in Steam.")
        #expect(!problems.isHidden)
        let counts = try #require(
            find("SettingsInstallCountsStatsLabel", in: page.view) as? NSTextField
        )
        #expect(counts.stringValue == "2 archives, 0 plugins, 0 records")
        #expect(find("SettingsInstallStatsLabel", in: page.view) != nil)
        #expect(find("SettingsChooseGameFolderControl", in: page.view) != nil)
    }

    /// Agent control starts on and the developer console off; each box writes its setting.
    @Test(arguments: [
        ("SettingsAgentControlControl", PlayerSettingID.agentControl),
        ("SettingsDeveloperConsoleControl", PlayerSettingID.developerConsole)
    ])
    func aDeveloperBoxWritesItsSetting(_ box: (id: String, setting: PlayerSettingID)) throws {
        let store = PlayerSettingsStore(persistence: nil)
        let page = SettingsViewController()
        page.playerSettings = { store }
        page.loadViewIfNeeded()
        let control = try #require(button(box.id, in: page.view))
        let startsOn = box.setting == .agentControl
        #expect(control.state == (startsOn ? .on : .off))
        control.performClick(nil)
        #expect(store.bool(box.setting) == !startsOn)
    }

    @Test func theSidebarSwitchShowsDetailsOnEveryPage() throws {
        let defaults = try #require(UserDefaults(suiteName: "LauncherDetailsTests"))
        defaults.removePersistentDomain(forName: "LauncherDetailsTests")
        defer { defaults.removePersistentDomain(forName: "LauncherDetailsTests") }
        let layout = LauncherPageLayout(userDefaults: defaults)
        let note = layout.detail(NSView())
        #expect(note.isHidden)
        let toggle = LauncherDetailsSwitchView(defaults: defaults)
        #expect(toggle.control.accessibilityIdentifier() == "LauncherShowDetailsControl")
        toggle.control.performClick(nil)
        #expect(!note.isHidden)
    }

    @Test func playResumesTheNewestSaveOnlyWhenAsked() {
        let settings = SettingsStore.shared
        let resumes = settings.value(LaunchPreferences.resumesLatestSaveSetting)
        let skips = settings.value(LaunchPreferences.skipsMainMenuSetting)
        defer {
            settings.set(resumes, for: LaunchPreferences.resumesLatestSaveSetting)
            settings.set(skips, for: LaunchPreferences.skipsMainMenuSetting)
        }
        settings.set(false, for: LaunchPreferences.resumesLatestSaveSetting)
        let page = LaunchPageViewController(context: LauncherContext(actions: RecordingActions()))
        page.loadViewIfNeeded()
        page.show(ContinueOffer(
            slot: "quick", title: "Lydia, level 12", date: nil, disabledReason: nil
        ))
        #expect(page.skipMainMenuRow.isHidden)
        page.resumeControl.performClick(nil)
        #expect(settings.value(LaunchPreferences.resumesLatestSaveSetting))
        #expect(!page.skipMainMenuRow.isHidden)
        if page.skipMainMenuControl.state == .off {
            page.skipMainMenuControl.performClick(nil)
        }
        #expect(page.launchPlan == .resume(slot: "quick"))
        #expect(page.playSummary.stringValue == "Loads Lydia, level 12")
        page.skipMainMenuControl.performClick(nil)
        #expect(page.launchPlan == .mainMenu)
        page.show(ContinueOffer.noSaves)
        #expect(page.playSummary.stringValue.hasPrefix("No save to resume: "))
    }

    @Test func theAssetStatusLinksToItsPage() throws {
        let context = LauncherContext(actions: RecordingActions())
        var shown: [String] = []
        context.showPage = { shown.append($0) }
        let page = LaunchPageViewController(context: context)
        page.loadViewIfNeeded()
        try #require(button("LauncherAssetOptimisationLinkControl", in: page.view))
            .performClick(nil)
        #expect(shown == ["assetOptimisation"])
    }

    @Test func survivalModeIsOffByDefaultAndTheMenuWritesBothSettings() throws {
        let store = PlayerSettingsStore(persistence: nil)
        let page = SettingsViewController()
        page.playerSettings = { store }
        page.loadViewIfNeeded()
        let menu = try #require(
            find("SettingsSurvivalModeControl", in: page.view) as? NSPopUpButton
        )
        #expect(menu.titleOfSelectedItem == "Off")
        menu.selectItem(withTitle: "On")
        menu.sendAction(menu.action, to: menu.target)
        #expect(store.bool(.survivalMode))
        #expect(!store.bool(.survivalModeAsk))
        menu.selectItem(withTitle: "Ask in a new game")
        menu.sendAction(menu.action, to: menu.target)
        #expect(!store.bool(.survivalMode))
        #expect(store.bool(.survivalModeAsk))
    }

    @Test func theStartupLogoIsALaunchOption() throws {
        let store = PlayerSettingsStore(persistence: nil)
        let context = LauncherContext(actions: RecordingActions())
        context.playerSettings = { store }
        let page = LaunchPageViewController(context: context)
        page.loadViewIfNeeded()
        let logo = try #require(button("LaunchStartupLogoControl", in: page.view))
        let before = store.bool(.startupLogo)
        logo.performClick(nil)
        #expect(store.bool(.startupLogo) == !before)
        #expect(button("LaunchSurvivalModeControl", in: page.view) == nil)
    }

    private func button(_ identifier: String, in view: NSView) -> NSButton? {
        find(identifier, in: view) as? NSButton
    }

    private func find(_ identifier: String, in view: NSView) -> NSView? {
        if view.accessibilityIdentifier() == identifier {
            return view
        }
        return view.subviews.lazy.compactMap { find(identifier, in: $0) }.first
    }
}
