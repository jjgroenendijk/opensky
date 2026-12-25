// The measured AS2 contract of `Interface\quest_journal.swf`, the system menu.
// It has no AppKit and no renderer, so the CLI builds it and tests drive it with
// synthetic AS2. The selector it shows is SystemMenuModel.swift.

import Foundation
public import OpenSkyFormatsSWF
public import OpenSkyMenusInterface

/// Which rows of the System page cannot be chosen now.
nonisolated public struct SystemMenuRowStates: Equatable, Sendable {
    let savingDisabled: Bool
    let loadingDisabled: Bool

    public init(savingDisabled: Bool = false, loadingDisabled: Bool = false) {
        self.savingDisabled = savingDisabled
        self.loadingDisabled = loadingDisabled
    }

    /// In the order of the movie's rows: Quicksave, Save, and Load.
    var disabled: [Bool] {
        [savingDisabled, savingDisabled, loadingDisabled]
    }
}

nonisolated public enum SystemMenuMovieBridge: Sendable {
    public static let moviePath = "interface\\quest_journal.swf"
    /// Ticks the top-level fade needs to settle after `ShowMenu`, measured
    /// against the install.
    public static let activationTicks = 20
    /// The `QuestJournalBase` instance. Page switching is a direct method on
    /// this clip; engine lifecycle calls are `GameDelegate` callbacks.
    public static let menuPath = "/QuestJournalFader/Menu_mc"
    public static let systemPagePath = "\(menuPath)/SystemFader/Page_mc"
    public static let systemCategoryListPath = "\(systemPagePath)/CategoryList_mc/List_mc"
    static let settingsCategoryListPath = "\(systemPagePath)/SettingsPanel/List_mc"
    static let systemFaderPath = "\(menuPath)/SystemFader"
    public static let questsFaderPath = "\(menuPath)/QuestsFader"
    static let statsFaderPath = "\(menuPath)/StatsFader"

    /// `PLATFORM_PC_KBMOUSE`, the value the movie's platform switch expects for
    /// keyboard and mouse.
    public static let pcPlatform = 0.0

    /// Movie-to-engine calls that do not mutate OpenSky state yet. The boolean
    /// queries return false; the rest are notifications or requests whose data
    /// consumers are outside the system-page surface.
    public static let sinkHostFunctions = [
        "myLog", "PlaySound", "PlayOKSound", "RememberCurrentTabIndex",
        "RequestPlayerInfo", "ShouldShowKinectTunerOption", "ModManager", showModCall,
        // `activate` answers this one; a list that refreshes earlier asks it too.
        "SetSaveDisabled"
    ]
    public static let falseHostFunctions = ["GetIsRemoteDevice"]
    /// The Quit row asks `RequestIsOnPC` and builds its Main Menu and Desktop list only on
    /// true.
    public static let trueHostFunctions = ["RequestIsOnPC"]
    /// `InitExtensions` asks this before `SystemPage.onLoad` fills the list, and the
    /// answer adds `$CREATIONS` only to a filled list. So the answer waits for `activate`.
    static let showModCall = "ShouldShowMod"
    /// The callback `ShouldShowMod` names; true adds the `$CREATIONS` row.
    static let showModCallback = "SetShowMod"
    static let creationsLabel = "$CREATIONS"
    /// `SetVersionText([field])`: the System page asks for the version in its corner.
    public static let versionTextCall = "SetVersionText"
    /// The app's own version, or "dev" for a tool without one.
    public static let appVersion = Bundle.main
        .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

    /// Scaleform's UI-sound hook, which the movie reaches for as a plain
    /// `_global` function rather than through `GameDelegate`. OpenSky has no UI
    /// sound bank yet, so it is a no-op rather than a missing name.
    public static let globalSinkFunctions = ["gfxProcessSound"]

    /// `PageArray` is `[Quests, Stats, System]`, measured from the live movie.
    public static let systemTabIndex = 2

    // MARK: - Bring-up

    /// Installs the surface the movie reaches for *during* `start()`. Bring-up
    /// is the first thing that calls out to the host, so this must run before
    /// the runtime is started (`Renderer.startSWFRuntime(prepare:)`).
    public static func prepare(runtime: SWFMovieRuntime) {
        for name in sinkHostFunctions {
            runtime.registerHostFunction(name) { _ in .undefined }
        }
        for name in falseHostFunctions {
            runtime.registerHostFunction(name) { _ in .boolean(false) }
        }
        for name in trueHostFunctions {
            runtime.registerHostFunction(name) { _ in .boolean(true) }
        }
        runtime.registerHostFunction(versionTextCall) { call in
            writeText(appVersion, to: call.arguments.first, runtime: call.movie)
            return .undefined
        }
        let global = runtime.runtime.globalObject
        for name in globalSinkFunctions {
            AS2Runtime.method(runtime.runtime, on: global, name: name) { _ in .undefined }
        }
    }

    /// Opens the journal movie directly on its System page. Runs after
    /// `start()` because `InitExtensions` and `ShowMenu` are installed by the
    /// placed `QuestJournalBase` instance. The movie asks for the state of its rows while
    /// the tab opens, so `rowStates` is there first.
    public static func activate(
        runtime: SWFMovieRuntime,
        rowStates: @escaping @MainActor @Sendable () -> SystemMenuRowStates = { .init() },
        onClose: @escaping @MainActor @Sendable () -> Void
    ) {
        registerRowStates(runtime: runtime, rowStates: rowStates)
        runtime.registerHostFunction("CloseMenu") { _ in
            MainActor.assumeIsolated {
                onClose()
            }
            return .undefined
        }
        runtime.callMovie("SetPlatform", arguments: [.number(pcPlatform)])
        runtime.callMovie("InitExtensions")
        runtime.callMovie("ShowMenu")
        openTab(systemTabIndex, runtime: runtime)
        if !entryLabels(runtime: runtime).contains(creationsLabel) {
            runtime.callMovie(showModCallback, atPath: menuPath, arguments: [.boolean(true)])
        }
    }

    /// `activate(runtime:onClose:)`, with the button art the movie asks for by user event.
    static func activate(
        runtime: SWFMovieRuntime,
        buttonName: @escaping @MainActor @Sendable (String) -> String?,
        rowStates: @escaping @MainActor @Sendable () -> SystemMenuRowStates,
        onClose: @escaping @MainActor @Sendable () -> Void
    ) {
        activate(runtime: runtime, rowStates: rowStates, onClose: onClose)
        MenuMovieButtonArt.register(runtime: runtime, buttonName: buttonName)
    }

    /// `SetSaveDisabled` hands over the row objects, Quicksave, Save, and Load first. The
    /// others stay as they are.
    /// See docs/skyrim/ui/system-menu.md.
    static func registerRowStates(
        runtime: SWFMovieRuntime,
        rowStates: @escaping @MainActor @Sendable () -> SystemMenuRowStates
    ) {
        runtime.registerHostFunction("SetSaveDisabled") { call in
            let states = MainActor.assumeIsolated { rowStates() }
            for case let (.object(row), isDisabled) in zip(call.arguments, states.disabled) {
                row.assign(.boolean(isDisabled), for: "disabled")
            }
            return .undefined
        }
    }

    /// The movie asks for the state of its rows again and draws them.
    public static func refreshRows(runtime: SWFMovieRuntime) {
        runtime.callMovie("RefreshSystemButtons")
    }

    /// Routes the toolkit-free engine menu event into the Flash key model.
    /// Pointer deltas have no absolute stage position, so they remain
    /// unsupported here and fall back to the engine selector.
    @discardableResult
    public static func handle(_ event: MenuInputEvent, runtime: SWFMovieRuntime) -> Bool {
        if
            case .button(.accept) = event,
            openSelectedSystemPage(runtime: runtime)
        {
            return true
        }
        guard let key = pageKey(event) ?? event.swfKey else {
            return false
        }
        let down = runtime.handle(.keyDown(code: key.code, ascii: key.ascii))
        let up = runtime.handle(.keyUp(code: key.code))
        return down || up
    }

    /// The System page reads X as Delete and T as Characters, beside the gamepad buttons.
    /// Its pages go back on `NavigationCode.TAB`, never on `ESCAPE`, so cancel is Tab.
    static func pageKey(_ event: MenuInputEvent) -> (code: Int, ascii: Int)? {
        switch event {
        case .button(.cancel): (SWFKeyCode.tab, 9)
        case .button(.xButton): (88, 120)
        case .button(.yButton): (84, 116)
        default: nil
        }
    }

    // MARK: - Readout

    /// Faults and distinct unresolved names, for the verification readout.
    static func diagnostics(runtime: SWFMovieRuntime) -> (faults: Int, missingNames: Int) {
        let tally = runtime.tally
        return (tally.faultTotal, tally.missingNames.count)
    }

    /// The page brought to the front, derived from the actual System category
    /// rows rather than a bridge-owned flag.
    static func currentState(runtime: SWFMovieRuntime) -> String? {
        guard
            let fader = runtime.node(atPath: systemFaderPath, from: runtime.root),
            let index = fader.timeline?.frameIndex(forLabel: "forceFade"),
            fader.currentFrame == index
        else {
            return nil
        }
        return "System"
    }

    /// The row labels the movie actually built, read back from the list's own
    /// entry array. These prove that the expected movie loaded; `currentState`
    /// separately proves that activation brought the System page to the front.
    public static func entryLabels(runtime: SWFMovieRuntime) -> [String] {
        MenuMovieEntryList.labels(atPath: systemCategoryListPath, runtime: runtime)
    }

    /// Settings categories reached by activating the `$SETTINGS` system row.
    static func settingsCategoryLabels(runtime: SWFMovieRuntime) -> [String] {
        MenuMovieEntryList.labels(atPath: settingsCategoryListPath, runtime: runtime)
    }

    // MARK: - Private

    /// Selects a tab as the game does: the movie brings the page to the front, and the tab
    /// group's change starts it. See docs/skyrim/ui/system-menu.md.
    static func openTab(_ index: Int, runtime: SWFMovieRuntime) {
        runtime.callMovie("RestoreSavedSettings", arguments: [.integer(index), .boolean(false)])
    }

    private static func openSelectedSystemPage(runtime: SWFMovieRuntime) -> Bool {
        guard
            selectedEntry(runtime: runtime) == .settings,
            let state = runtime.runtime.registeredClass(named: "SystemPage")?
                .lookup("SETTINGS_CATEGORY_STATE")?.property.value
        else {
            return false
        }
        runtime.callMovie("StartState", atPath: systemPagePath, arguments: [state])
        return true
    }

    /// The movie's row text for each engine row.
    public static let rowEntries: [String: SystemMenuEntry] = [
        "$QUICKSAVE": .quicksave, "$SAVE": .save, "$LOAD": .load,
        "$INSTALLED CONTENT": .installedContent, "$SETTINGS": .settings,
        "$CONTROLS": .controls, "$HELP": .help, "$QUIT": .quit
    ]

    /// The engine row the movie's highlighted row stands for.
    public static func selectedEntry(runtime: SWFMovieRuntime) -> SystemMenuEntry? {
        guard let index = selectedRow(runtime: runtime) else { return nil }
        let labels = entryLabels(runtime: runtime)
        return labels.indices.contains(index) ? rowEntries[labels[index]] : nil
    }

    /// The movie's highlighted row of the System list.
    public static func selectedRow(runtime: SWFMovieRuntime) -> Int? {
        guard
            let list = runtime.node(atPath: systemCategoryListPath, from: runtime.root),
            case let .number(selected) = list.object.lookup("iSelectedIndex")?.property.value,
            selected.isFinite
        else { return nil }
        return Int(selected)
    }
}
