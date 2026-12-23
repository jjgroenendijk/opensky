// The measured AS2 contract of `Interface\startmenu.swf`, the main menu. It has
// no renderer, so tests drive it with synthetic AS2. The flags and calls are in
// docs/skyrim/ui/main-menu.md.

import Foundation
public import OpenSkyFormatsSWF
public import OpenSkyMenusInterface

nonisolated public enum TitleMenuMovieBridge: Sendable {
    public static let moviePath = "interface\\startmenu.swf"
    public static let menuPath = "/MenuHolder/Menu_mc"
    public static let listPath = "\(menuPath)/MainListHolder/List_mc"
    /// One readout lists the characters, then one character's saves.
    public static let saveLoadPanelPath = "\(menuPath)/SaveLoadPanel_mc"
    public static let saveLoadListPath = "\(saveLoadPanelPath)/List_mc"
    static let saveLoadStates: Set = ["CharacterSelection", "SaveLoad"]
    public static let mainState = "Main"
    /// Ticks the list needs to lay out its rows after `sendMenuProperties`.
    static let activationTicks = 20

    /// Movie-to-engine calls that only report sounds, logs, and state names.
    static let sinkHostFunctions = [
        "myLog", "PlaySound", "StartState", "currentState", "fadeOutStarted"
    ]
    static let globalSinkFunctions = ["gfxProcessSound"]

    /// The movie's calls when the player picks a main row. New asks the engine for its
    /// question; the movie calls `StartNewGame` after a yes and its fade.
    enum Request: String, CaseIterable, Sendable {
        case resume = "CONTINUE"
        case new = "NEW"
        case startNewGame = "StartNewGame"
        case continueLastSaved = "ContinueLastSavedGame"
        case credits = "OpenCreditsMenu"
        case quit = "QuitToDesktop"
    }

    /// The movie's `GameDelegate` callback that shows a yes-or-no question before New.
    static let confirmNewGameCallback = "ConfirmNewGame"
    /// The same before Continue; the movie calls `ContinueLastSavedGame` after a yes.
    static let confirmContinueCallback = "ConfirmContinue"

    /// The 14 flags of `sendMenuProperties`. Flag 9 set skips the login screen.
    static func menuProperties(hasSaves: Bool, version: String) -> [AS2Value] {
        var flags = [AS2Value](repeating: .boolean(false), count: 14)
        flags[0] = .boolean(true)
        flags[1] = .boolean(hasSaves)
        flags[2] = .string(version)
        flags[9] = .boolean(true)
        return flags
    }

    /// Runs before `start()`, because bring-up already calls the host.
    static func prepare(
        runtime: SWFMovieRuntime,
        onRequest: @escaping @MainActor @Sendable (Request) -> Void
    ) {
        for name in sinkHostFunctions {
            runtime.registerHostFunction(name) { _ in .undefined }
        }
        let global = runtime.runtime.globalObject
        for name in globalSinkFunctions {
            AS2Runtime.method(runtime.runtime, on: global, name: name) { _ in .undefined }
        }
        for request in Request.allCases {
            runtime.registerHostFunction(request.rawValue) { _ in
                MainActor.assumeIsolated {
                    onRequest(request)
                }
                return .undefined
            }
        }
    }

    /// Opens the movie on its Main state with the list focused. The movie focuses
    /// `Menu_mc`, where keys move nothing; the game routes them to the list.
    static func activate(runtime: SWFMovieRuntime, hasSaves: Bool, version: String) {
        runtime.callMovie("SetPlatform", arguments: [.number(0), .boolean(false)])
        runtime.callMovie("InitExtensions")
        runtime.callMovie(
            "sendMenuProperties",
            arguments: menuProperties(hasSaves: hasSaves, version: version)
        )
        runtime.focus(runtime.node(atPath: listPath, from: runtime.root))
    }

    /// The game moves key focus when the movie changes state; OpenSky owns the
    /// focus target, so it follows the state here.
    public static func followStateFocus(runtime: SWFMovieRuntime) {
        let path: String
        switch currentState(runtime: runtime) {
        case mainState: path = listPath
        case let state? where saveLoadStates.contains(state): path = saveLoadListPath
        default: return
        }
        guard
            let node = runtime.node(atPath: path, from: runtime.root),
            runtime.focusTarget !== node
        else { return }
        runtime.focus(node)
    }

    /// Leaves a row OpenSky does not draw yet, such as the credits.
    static func returnToMain(runtime: SWFMovieRuntime) {
        runtime.callMovie("StartState", atPath: menuPath, arguments: [.string(mainState)])
        runtime.focus(runtime.node(atPath: listPath, from: runtime.root))
    }

    /// The key and its ASCII value that delete a save in the Load list.
    static let deleteKey = (code: 88, ascii: 120)

    @discardableResult
    public static func handle(_ event: MenuInputEvent, runtime: SWFMovieRuntime) -> Bool {
        guard let key = event.swfKey else { return false }
        return press(key, runtime: runtime)
    }

    /// A key for the title movie, whose Load list also takes X for Delete.
    @discardableResult
    static func handleTitle(_ event: MenuInputEvent, runtime: SWFMovieRuntime) -> Bool {
        event == .button(.xButton)
            ? press(deleteKey, runtime: runtime) : handle(event, runtime: runtime)
    }

    private static func press(_ key: (code: Int, ascii: Int), runtime: SWFMovieRuntime) -> Bool {
        let down = runtime.handle(.keyDown(code: key.code, ascii: key.ascii))
        let up = runtime.handle(.keyUp(code: key.code))
        return down || up
    }

    /// Hover and click go to the movie's own row clips, which select a row on
    /// rollover and pick it on press. A point in the letterbox bars hits nothing.
    @discardableResult
    public static func handle(_ event: MenuPointerEvent, runtime: SWFMovieRuntime) -> Bool {
        guard
            let stage = SWFInputMapping.stagePoint(
                viewportPoint: event.location,
                frameSize: runtime.movie.frameSize,
                viewportPixels: event.viewSize
            )
        else { return false }
        return switch event.phase {
        case .moved: runtime.handle(.pointerMoved(x: stage.x, y: stage.y))
        case .pressed: runtime.handle(.pointerPressed(x: stage.x, y: stage.y))
        case .released: runtime.handle(.pointerReleased(x: stage.x, y: stage.y))
        }
    }

    /// The main row the movie has selected, or nil when it has none.
    static func selectedIndex(runtime: SWFMovieRuntime) -> Int? {
        guard
            let list = runtime.node(atPath: listPath, from: runtime.root),
            case let .number(index) = list.object.lookup("iSelectedIndex")?.property.value,
            index.isFinite, index >= 0
        else { return nil }
        return Int(index)
    }

    static func entryLabels(runtime: SWFMovieRuntime) -> [String] {
        MenuMovieEntryList.labels(atPath: listPath, runtime: runtime)
    }

    public static func currentState(runtime: SWFMovieRuntime) -> String? {
        guard
            let menu = runtime.node(atPath: menuPath, from: runtime.root),
            case let .string(state) = menu.object.lookup("strCurrentState")?.property.value
        else { return nil }
        return state
    }
}
