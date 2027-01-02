// The system menu: opening it pushes the engine's menu stack, which pauses the
// world sim and routes keys here. The vanilla movie is an optional
// presentation over `SystemMenuModel`. See docs/skyrim/ui/system-menu.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface
import OpenSkyRendering

/// What the system menu reads from the app. The world is also the one menu
/// input consumer, which routes by the top of the menu stack.
public protocol SystemMenuWorld: SWFLayerWorld, MenuInputConsumer {
    var audioEnabled: Bool { get }
    func quitApplication()
    /// Ends the session and shows the title menu.
    func quitToMainMenu()
}

public final class SystemMenuCoordinator {
    public static let identifier = MenuIdentifier.systemMenu

    public internal(set) var model = SystemMenuModel()
    public internal(set) var settingsPage: SettingsPageModel
    public internal(set) var controlsPage = ControlsPageModel()
    var quitPage: ConfirmationModel?
    /// The Help or Installed Content page while one is up.
    public internal(set) var topicPage: SystemMenuTopicPageModel?
    /// Set by the app; nil leaves both topic pages empty.
    public weak var topicSource: (any SystemMenuTopicSource)?
    public let settings: PlayerSettingsCoordinator
    public weak let saves: any SaveGameService?
    /// On by default, so play mode draws the menu. The HUD is suspended while
    /// the movie holds the one SWF layer.
    public private(set) var movieEnabled = true
    /// Calls the movie made during the last event or frame, answered after it.
    var pendingMovieCalls: [SystemMenuMovieBridge.Call] = []
    /// The movie's `SystemPage` state at the last check, to see a topic's text close.
    var lastMovieState: Int?
    let dataRoot = SystemMenuDataRoot()

    private let menuMode: MenuModeController
    private let movies: any MenuMovieLoading
    let hud: HUDCoordinator
    weak let world: any SystemMenuWorld?
    /// The Survival Mode plugin's globals, which decide whether its row shows.
    weak let survival: any SurvivalModeWorld?
    /// The date and level the bottom bar shows.
    public weak var bottomBar: (any JournalBottomBarSource)?
    let saving: SystemMenuSaveWork

    public init(
        menuMode: MenuModeController,
        movies: any MenuMovieLoading,
        hud: HUDCoordinator,
        settings: PlayerSettingsCoordinator,
        saves: any SaveGameService?,
        survival: any SurvivalModeWorld?,
        world: any SystemMenuWorld? = nil
    ) {
        self.menuMode = menuMode
        self.movies = movies
        self.hud = hud
        self.settings = settings
        self.saves = saves
        self.world = world
        self.survival = survival
        settingsPage = SettingsPageModel(catalog: settings.store.catalog)
        saving = SystemMenuSaveWork(saves: saves, hud: hud)
    }

    var saveLoadPage: SaveLoadPageModel? {
        get { saving.page }
        set { saving.page = newValue }
    }

    /// The result of the last save, load, or remap, for the readout.
    var lastMessage: String? {
        get { saving.message }
        set { saving.message = newValue }
    }

    var saveWork: Task<Void, Never>? {
        saving.work
    }

    lazy var movie = MenuMovieSession(
        movies: movies, hud: hud, label: "system menu movie", logCategory: "SystemMenu"
    ) { [weak self] in self?.world?.renderer }

    public var movieLoaded: Bool {
        movie.isLoaded
    }

    var movieError: String? {
        movie.error
    }

    var renderer: (any RendererPort)? {
        world?.renderer
    }

    public var isOpen: Bool {
        model.isOpen
    }

    public func open() {
        guard !model.isOpen else { return }
        model.open()
        menuMode.inputConsumer = world
        menuMode.present(Self.identifier)
        if let saves {
            Task { [weak saves] in _ = await saves?.refreshSaveRows() }
        }
        if movieEnabled {
            startMovie()
        }
    }

    public func close() {
        guard model.isOpen else { return }
        model.close()
        dismiss()
    }

    /// Resume and cancel close the model first, so this skips the model guard.
    private func dismiss() {
        menuMode.dismiss(Self.identifier)
        movie.stop()
    }

    func setMovieEnabled(_ enabled: Bool) {
        guard enabled != movieEnabled else { return }
        movieEnabled = enabled
        guard model.isOpen else { return }
        if enabled {
            startMovie()
        } else {
            movie.stop()
        }
    }

    /// The settings store owns the value; this reads and writes through it.
    var masterVolume: Float {
        get { settings.masterVolume }
        set { settings.masterVolume = newValue }
    }

    /// On the main page the movie moves its own highlight, and accept opens the
    /// engine row the movie shows. A sub-page has its own model.
    public func route(_ event: MenuInputEvent) {
        InputRoutes(owner: self).route(event)
    }

    /// A sub-page is state on the model, not a second menu on the stack.
    func apply(_ outcome: SystemMenuOutcome) {
        switch outcome {
        case .resume:
            dismiss()
        case .quicksave:
            quicksave()
        case let .showPage(page):
            showPage(page)
        }
    }

    // MARK: - Movie

    /// A missing install or a movie the AS2 subset cannot run degrades to a
    /// readout, never to a thrown error out of a control action.
    private func startMovie() {
        movie.start(
            path: SystemMenuMovieBridge.moviePath,
            activationTicks: SystemMenuMovieBridge.activationTicks,
            prepare: SystemMenuMovieBridge.prepare(runtime:)
        ) { [weak self] runtime in
            SystemMenuMovieBridge.activate(runtime: runtime, buttonName: { [weak self] event in
                self?.settings.buttonName(
                    forUserEvent: event, gamepad: (self?.renderer?.swfGamepadCount ?? 0) > 0
                )
            }, rowStates: { [weak self] in
                self?.saving.rowStates ?? SystemMenuRowStates()
            }, onClose: { [weak self] in
                self?.close()
            })
            SystemMenuMovieBridge.showPlayerInfo(from: self?.bottomBar, runtime: runtime)
            SettingsMovieBridge.register(
                runtime: runtime,
                onRequest: { [weak self] group in self?.openSettingsCategory(group) ?? [] },
                onChange: { [weak self] row, value in self?.changeSetting(id: row, to: value) }
            )
            SystemMenuMovieBridge.registerCalls(
                runtime: runtime,
                mappings: { [weak self] in self?.movieMappingRows() ?? [] },
                onCall: { [weak self] call in self?.pendingMovieCalls.append(call) }
            )
            SystemMenuMovieBridge.registerTopics(
                runtime: runtime,
                topics: { [weak self] page in self?.showTopicPage(page)?.topics ?? [] },
                open: { [weak self] index in self?.openTopic(index) }
            )
        }
    }

    public var snapshot: SystemMenuControlSnapshot {
        let root = dataRoot.readout
        return SystemMenuControlSnapshot(
            dataRootPath: root.path,
            dataRootSource: root.source,
            audioEnabled: world?.audioEnabled ?? false,
            movieEnabled: movieEnabled,
            page: pageSnapshot
        )
    }
}

extension SystemMenuCoordinator {
    /// Routes one input event.
    struct InputRoutes {
        unowned let owner: SystemMenuCoordinator

        func route(_ event: MenuInputEvent) {
            guard owner.model.isOpen else { return }
            if owner.sendsToMovie(event) {
                owner.sendToMovie(event)
                return
            }
            guard owner.model.page == .main else {
                owner.routePage(event)
                return
            }
            if
                owner.movieLoaded, event == .button(.accept),
                let entry = owner.renderer?.swfRuntime
                    .flatMap(SystemMenuMovieBridge.selectedEntry(runtime:))
            {
                owner.model.select(entry)
            }
            if let outcome = owner.model.handle(event) {
                owner.apply(outcome)
            }
        }
    }
}
