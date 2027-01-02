// The title menu: Continue, New, Load, and Quit over a held world. It shows
// the vanilla main menu movie when it loads; see docs/skyrim/ui/main-menu.md.

import Foundation
public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyRendering

/// What the title menu does in the running game.
public protocol TitleMenuWorld: AnyObject {
    var menuInputConsumer: (any MenuInputConsumer)? { get }
    var renderer: (any RendererPort)? { get }
    /// Shows the logo scene in place of the world, as the game does.
    func showTitleBackdrop(_ shown: Bool)
    /// Loads no world until the player picks a start, because a save can be in another world.
    func holdWorldLoading()
    /// Clears the session, starts the opening quests, and places the player.
    func startNewGame(at start: NewGameStart)
    func quitApplication()
    /// The install's files, for the credits text; nil without game data.
    var gameFiles: (any GameFileSource)? { get }
    /// The credits speed and the version number; vanilla without game data.
    var titleSettings: TitleMenuSettings { get }
}

nonisolated public enum TitleMenuEntry: String, CaseIterable, Sendable {
    case resume = "Continue"
    case new = "New"
    case load = "Load"
    case quit = "Quit"
}

public final class TitleMenuCoordinator {
    public static let identifier = MenuIdentifier.titleMenu

    public private(set) var isOpen = false
    /// A game was started or loaded in this run, so one is in progress behind the menu.
    public internal(set) var gameStarted = false
    public private(set) var selectedIndex = 0
    public internal(set) var loadPage: SaveLoadPageModel?
    public internal(set) var lastResult: String?
    public weak let saves: any SaveGameService?
    /// The movie is the menu the player sees; the engine rows stay the fallback.
    public private(set) var movieEnabled = true
    /// The credits movie has the layer in place of the title movie.
    public internal(set) var creditsShown = false
    /// The credits movie asked to close; applied after its step.
    var creditsClosing = false
    /// A row the movie picked during input, applied once the movie returns.
    var pendingRequest: TitleMenuMovieBridge.Request?
    /// Load list calls from the movie, answered once its input event ends.
    var pendingLoadCalls: [TitleMenuLoadBridge.Call] = []
    var framePacer = MenuMovieFramePacer()
    /// The saves of the character picked in the movie's Load list.
    var loadListRows: [SaveSlotRow] = []
    /// The running load; one at a time.
    public private(set) var loadWork: Task<Void, Never>?
    /// The running delete; one at a time.
    public internal(set) var deleteWork: Task<Void, Never>?
    /// Reads the save list, then starts the movie.
    private(set) var openWork: Task<Void, Never>?
    private let menuMode: MenuModeController
    let movies: (any MenuMovieLoading)?
    let hud: HUDCoordinator?
    weak let world: (any TitleMenuWorld)?

    public init(
        menuMode: MenuModeController, movies: (any MenuMovieLoading)? = nil,
        hud: HUDCoordinator? = nil,
        saves: any SaveGameService?, world: (any TitleMenuWorld)? = nil
    ) {
        self.menuMode = menuMode
        self.saves = saves
        self.movies = movies
        self.hud = hud
        self.world = world
    }

    lazy var movie = MenuMovieSession(
        movies: movies, hud: hud, label: "title movie", logger: Self.movieLogger
    ) { [weak self] in self?.world?.renderer }

    public var movieLoaded: Bool {
        movie.isLoaded
    }

    var movieError: String? {
        movie.error
    }

    /// Continue shows only when an OpenSky save exists, once the list has been read.
    /// It never picks an import.
    public var entries: [TitleMenuEntry] {
        let hasSaves = saves?.saveRows.contains { !$0.isImport } ?? false
        return TitleMenuEntry.allCases.filter { $0 != .resume || hasSaves }
    }

    /// Quit to Main Menu leaves a game behind it, so Continue asks first.
    public func openAfterGame() {
        gameStarted = true
        open()
    }

    public func open() {
        guard !isOpen else { return }
        isOpen = true
        selectedIndex = 0
        loadPage = nil
        menuMode.inputConsumer = world?.menuInputConsumer
        menuMode.present(Self.identifier)
        world?.holdWorldLoading()
        guard let saves else {
            if movieEnabled {
                startMovie()
            }
            return
        }
        // The movie reads Continue and Load from the save list once, at start.
        // Weak until it runs: the game can end first, and its parts go with it.
        openWork = Task { [weak self, weak saves] in
            guard let self, let saves else { return }
            let rows = await saves.refreshSaveRows()
            loadPage?.replaceRows(rows)
            if isOpen, movieEnabled, !movieLoaded {
                startMovie()
            }
        }
    }

    public func close() {
        guard isOpen else { return }
        isOpen = false
        loadPage = nil
        creditsShown = false
        creditsClosing = false
        menuMode.dismiss(Self.identifier)
        stopMovie()
    }

    public func route(_ event: MenuInputEvent) {
        guard isOpen else { return }
        if loadPage != nil {
            routeLoad(event)
            return
        }
        if creditsShown {
            routeCredits(event)
            return
        }
        if movieLoaded, let renderer = world?.renderer {
            routeMovie(event, renderer: renderer)
            return
        }
        let count = entries.count
        switch event {
        case .move(.up): selectedIndex = (selectedIndex + count - 1) % count
        case .move(.down): selectedIndex = (selectedIndex + 1) % count
        case .button(.accept): activate(entries[min(selectedIndex, count - 1)])
        default: break
        }
    }

    func activate(_ entry: TitleMenuEntry) {
        switch entry {
        case .resume:
            guard
                let newest = saves?.saveRows.filter({ !$0.isImport })
                    .max(by: { $0.savedAt < $1.savedAt })
            else {
                notify(saveTexts.noSavesNotice)
                return
            }
            load(newest.slot)
        case .new:
            newGame(at: .vanilla)
        case .load:
            loadPage = SaveLoadPageModel(
                mode: .load, rows: saves?.saveRows ?? [], texts: saveTexts
            )
            refreshSaveRows()
        case .quit:
            world?.quitApplication()
        }
    }

    func newGame(at start: NewGameStart) {
        close()
        gameStarted = true
        world?.startNewGame(at: start)
        switch start {
        case .vanilla: lastResult = "New game"
        case let .cell(editorID): lastResult = "New game at \(editorID)"
        }
    }

    private func routeLoad(_ event: MenuInputEvent) {
        guard var page = loadPage else { return }
        if event == .button(.xButton), page.confirmation == nil {
            page.requestDelete()
        }
        let action = page.handle(event)
        loadPage = page
        switch action {
        case let .load(slot): load(slot)
        case let .loadChangedContent(slot): load(slot, acceptingChangedContent: true)
        case let .delete(slot): deleteSave(slot: slot)
        case .back: loadPage = nil
        default: break
        }
    }

    public func load(_ slot: String, acceptingChangedContent: Bool = false) {
        guard let saves, loadWork == nil else { return }
        lastResult = "Loading \(slot)"
        loadWork = Task {
            do {
                try await saves.loadGame(
                    slot: slot, acceptingChangedContent: acceptingChangedContent
                )
                self.close()
                self.gameStarted = true
                self.lastResult = "Loaded \(slot)"
            } catch let failure as SaveFailure {
                self.notify(self.saveTexts.text(for: failure, fromMainMenu: true))
                if failure == .contentMissing {
                    self.loadPage?.askToLoadChangedContent(slot: slot)
                }
            } catch {
                self.lastResult = "Load failed: \(error)"
            }
            self.loadWork = nil
        }
    }

    private var saveTexts: SaveTexts {
        saves?.saveTexts ?? .vanilla
    }

    private func notify(_ text: String) {
        lastResult = text
        hud?.showNotification(text)
    }

    private func refreshSaveRows() {
        guard let saves else { return }
        Task { [weak self, weak saves] in
            guard let self, let saves else { return }
            let rows = await saves.refreshSaveRows()
            loadPage?.replaceRows(rows)
        }
    }

    public var snapshot: TitleMenuSnapshot {
        let runtime = movie.runtime
        return TitleMenuSnapshot(
            rows: loadPage?.titles ?? entries.map(\.rawValue),
            selectedIndex: loadPage?.selectedIndex ?? selectedIndex,
            isLoadPageOpen: loadPage != nil,
            lastResult: lastResult,
            movie: TitleMenuMovieSnapshot(
                isLoaded: movieLoaded,
                error: movieError,
                rows: runtime.map(TitleMenuMovieBridge.entryLabels(runtime:)) ?? [],
                selectedIndex: runtime.flatMap(TitleMenuMovieBridge.selectedIndex(runtime:)),
                state: runtime.flatMap(TitleMenuMovieBridge.currentState(runtime:))
            )
        )
    }
}
