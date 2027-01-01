// Hosts the MTKView, the input, and the draw loop. With game data it builds the
// session scope that holds every game object; without it the renderer draws
// `DemoScene`. Without Metal 4 it shows a message instead of crashing.

import AppKit
import MetalKit
import OpenSkyActorPresentation
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyMenus
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkyShaders
import OpenSkyWorld
import OpenSkyWorldInterface
import simd

final class GameViewController: NSViewController, GameWindowContent {
    /// Locator failure shown inside World. Settings remains reachable so the
    /// root can be corrected without relaunching or dismissing an alert loop.
    var startupErrorMessage: String?
    /// Set by the launch mode; the player setting can also ask for it.
    var startsAtTitleScreen = false
    /// Where Play starts, from the launcher. Ignored when `continueSlot` is set.
    var newGame: LaunchNewGame?
    /// The save the launcher's Continue loads.
    var continueSlot: String?

    /// Loaded off the main actor before the view loads, on the system default
    /// device the view also uses. Nil falls back to `DemoScene`.
    var cellSession: CellSession?
    /// The stage times of the load that built `cellSession`.
    var worldLoadReport: WorldLoadReport?
    /// Times the work between the load and the first frame.
    let sessionStart = SessionStartRecorder(wallClock: Date.init)
    /// Times the streamer's builds by asset phase; set only when a benchmark tour will run.
    var benchmarkLoadPhases: LoadPhaseRecorder?

    /// The menu fade and music duck seconds from the INI files.
    var soundMixTimings = SoundMixTimings()
    /// The game's frame time rules from its INI files, for every clock that steps the world.
    var frameTimeSmoothing = FrameTimeSmoothing()
    var pathfindingSettings = PathfindingSettings()
    /// The INI `uMaxSkinDecalPerActor`.
    var skinDecalsPerActor = SkinDecalRuntime.defaultPerActorLimit
    /// The INI `fInitialPowerAttackDelay`, in seconds.
    var powerAttackHoldDelay = PowerAttackSettings.vanilla.holdDelay

    /// Thread-safe effective INI and settings LOD values shared with the off-main
    /// DistantLODBuilder. AppDelegate replaces this before view load.
    var terrainLODConfigurationStore = TerrainLODConfigurationStore(
        snapshot: TerrainLODConfigurationSnapshot(
            configuration: .fallback,
            source: "safe defaults"
        )
    )

    /// The draw loop: the simulation and the renderer it drives. Only this file assigns it.
    private(set) var gameSession: GameSession?
    /// Every object of the loaded game. Nil without game data.
    private(set) var session: GameSessionScope?
    /// Runs once the session scope exists, such as to start a benchmark tour. The
    /// view can load before the shell sets it, so it also runs on a set.
    var onSessionStart: ((GameSessionScope) -> Void)? {
        didSet {
            if let session {
                onSessionStart?(session)
            }
        }
    }

    var renderer: Renderer? {
        gameSession?.renderer
    }

    /// Free-fly input shared with the renderer; the view writes it from
    /// NSEvents, the renderer drains it each frame.
    let cameraInput = CameraInputState()
    /// The clock every frame clock reads. Agent control freezes and steps it.
    let simulationClock = SteppedWallClock()

    /// Entering menu mode pauses the world sim and drops held world input.
    let menuMode = MenuModeController()

    /// Builds the plugin's string tables over the located install. Set by the
    /// AppDelegate; nil without game data, and the journal then shows editor IDs.
    /// Called once, lazily, because it walks the VFS.
    var localizedStringsLoader: (() -> LocalizedStrings)?

    /// Resource lookup over the install. Set by the AppDelegate; nil without game data.
    var audioFileSystem: (any GameFileSource)?
    /// The SWF movie loader; the AppDelegate sets its factory.
    let swfMovies = SWFMovieSource()

    /// The INI defaults under the player's own values. The AppDelegate sets the catalog.
    var settingsCatalog = PlayerSettingsCatalog.vanilla
    private(set) lazy var playerSettingsStore = PlayerSettingsStore(
        catalog: settingsCatalog, persistence: try? PlayerSettingsFile.defaultFile()
    )
    var keyNamesLoader: () -> KeyboardNameTable? = { nil }
    /// `interface\translations` for the `$` keys movies show; nil without game data.
    var menuTextLoader: (() -> LocalizedLabels)?
    var controlMapLoader: (() throws -> ControlMapFile)?
    /// The data root agent control reports and teleports load plugins from.
    var dataRoot: GameDataRoot?
    /// The files of the script log. They stay open over a load, and close with the game.
    private(set) lazy var scriptLogs = ScriptLogBook(
        options: dataRoot.map { root in
            ScriptLogOptions(ini: INISettings.load(
                candidates: TerrainLODSettings.iniCandidates(installURL: root.installURL)
            ))
        } ?? ScriptLogOptions(),
        files: ScriptLogDisk(folder: ScriptLogDisk.defaultFolder),
        now: { Date() },
        calendar: Calendar(identifier: .gregorian)
    )

    override func loadView() {
        let gameView = GameMetalView(frame: NSRect(x: 0, y: 0, width: 1280, height: 720))
        wireInput(gameView)
        view = gameView
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        guard let mtkView = view as? MTKView else { return }
        scriptLogs.start()

        if let startupErrorMessage {
            show(message: startupErrorMessage)
            return
        }

        guard let device = MTLCreateSystemDefaultDevice(), device.supportsFamily(.metal4) else {
            show(message: "OpenSky requires a GPU with Metal 4 support.")
            return
        }
        mtkView.device = device

        // With game data the renderer starts empty and streams cells in;
        // without it the renderer shows `DemoScene`.
        let loaded = cellSession.take()
        let provider = loaded?.data
        Renderer.prepareColorTarget(of: mtkView)

        do {
            let newGameSession = try sessionStart.measure(.renderer) {
                try GameSession(
                    view: mtkView,
                    scene: provider != nil ? RenderScene(instances: []) : nil,
                    camera: nil,
                    input: cameraInput,
                    movementConfiguration: provider?.movementConfiguration ?? .synthetic,
                    pipelineCache: PipelineCache(
                        device: device,
                        fileURL: PipelineCache.archiveURL(
                            gpuName: device.name, store: playerSettingsStore,
                            shaderLibrary: ShaderLibrary.url
                        )
                    ),
                    wallClock: simulationClock
                )
            }
            let newRenderer = newGameSession.renderer
            newGameSession.applyGraphicsSettings(playerSettingsStore)
            newGameSession.timeOfDay = TimeOfDaySettings.load()
            newGameSession.powerAttackHoldDelay = powerAttackHoldDelay
            // One frame time for every clock that steps the world, as in the game: a
            // cart's body on the camera clock must not drift from its horse.
            newGameSession.worldSimClock.smoothing = frameTimeSmoothing
            newGameSession.gameTime.frameClock.smoothing = frameTimeSmoothing
            newGameSession.cameraClock.smoothing = frameTimeSmoothing
            newRenderer.animationClock.smoothing = frameTimeSmoothing
            try newGameSession.weatherSteps.attachWeather(from: provider)
            newRenderer.mtkView(mtkView, drawableSizeWillChange: mtkView.drawableSize)
            mtkView.delegate = newRenderer
            gameSession = newGameSession
            if let loaded {
                startSession(loaded, gameSession: newGameSession)
            }
            sessionStart.waitForFirstFrame()
            newGameSession.frameSteps.register(.sessionStartTiming) { [weak sessionStart] _ in
                sessionStart?.frameDidDraw()
            }
        } catch {
            show(message: "Renderer setup failed: \(error)")
        }
    }

    private func startSession(_ loaded: CellSession, gameSession: GameSession) {
        let streamer = GameSessionScopeBuild.makeStreamer(
            session: loaded,
            renderer: gameSession.renderer,
            radius: terrainLODConfigurationStore.snapshot().configuration.loadedGridRadius
        )
        streamer.actors.npcVelocityObstaclesEnabled = pathfindingSettings.usesVelocityObstacles
        let session = GameSessionScope(
            worldData: loaded.data,
            cellRunner: loaded.runner,
            gameSession: gameSession,
            streamer: streamer,
            services: appServices,
            parts: GameSessionScopeFactories.init(scope:)
        )
        self.session = session
        session.titleSequence.frameClock.smoothing = frameTimeSmoothing
        sessionStart.measure(.systems) {
            session.start()
        }
        session.effects.skinDecalsPerActor = skinDecalsPerActor
        onSessionStart?(session)
        if playerSettingsStore.bool(.frameProfiler) {
            FrameProfileSwitch.apply(true, to: session)
        }
    }

    private var appServices: GameAppServices {
        GameAppServices(
            hostView: view,
            cameraInput: cameraInput,
            simulationClock: simulationClock,
            menuMode: menuMode,
            swfMovies: swfMovies,
            playerSettingsStore: playerSettingsStore,
            keyNamesLoader: keyNamesLoader,
            localizedStringsLoader: localizedStringsLoader,
            audioFileSystem: audioFileSystem,
            menuTextLoader: menuTextLoader,
            controlMapLoader: controlMapLoader,
            sessionStart: sessionStart,
            worldLoadReport: worldLoadReport,
            benchmarkLoadPhases: benchmarkLoadPhases,
            terrainLODConfigurationStore: terrainLODConfigurationStore,
            soundMixTimings: soundMixTimings,
            launch: GameLaunchChoice(
                startsAtTitleScreen: startsAtTitleScreen,
                newGame: newGame,
                continueSlot: continueSlot
            ),
            dataRoot: dataRoot,
            scriptLogs: scriptLogs
        )
    }
}

extension GameViewController {
    private func wireInput(_ gameView: GameMetalView) {
        gameView.input = cameraInput
        gameView.menuMode = menuMode
        gameView.onJournalKey = { [weak self] in self?.session?.journalMenu.open() }
        gameView.onInventoryKey = { [weak self] in self?.session?.inventoryMenu.open() }
        gameView.onInputEvent = { [weak self] event in
            self?.session?.messages.noteInputEvent(event)
        }
        gameView.onCommand = { [weak self] action in self?.session?.runCommand(action) }
        gameView.controlLocks = { [weak self] in self?.session?.playerControlLocks ?? .none }
        gameView.onControlRefused = { [weak self] in self?.session?.showControlRefusal($0) }
        gameView.onCapturedKey = { [weak self] code in
            self?.session?.systemMenu.captureKey(scanCode: code) ?? false
        }
        gameView.onConsoleKey = {
            guard ConsoleWindowController.isEnabled else { return false }
            NotificationCenter.default.post(
                name: ConsoleWindowController.toggleRequested,
                object: nil
            )
            return true
        }
        gameView.onMenuScroll = { [weak self] steps in
            self?.session?.mapMenu.zoom(steps: steps, gamepad: false)
            self?.session?.inventoryMenu.scroll(steps: steps)
            if let menu = self?.session?.containerMenu {
                ContainerMenuMouse(owner: menu).scroll(steps: steps)
            }
            self?.session?.menuScreens.scroll(steps: steps)
        }
        gameView.onMapTurnHeld = { [weak self] held in
            self?.session?.mapMenu.holdTurn(held)
        }
        gameView.onGameScroll = { [weak self] steps in
            self?.cameraInput.addZoom(steps: steps)
        }
        gameView.onEraseHeld = { [weak self] held in
            self?.session?.raceMenu.holdErase(held)
        }
        gameView.onMenuLetter = { [weak self] in
            _ = self?.session?.messages.press(letter: $0)
        }
        gameView.onTypedText = { [weak self] text in
            guard let session = self?.session else { return false }
            return session.raceMenu.type(text) || session.menuScreens.textEntry.type(text)
        }
    }

    private func show(message: String) {
        let label = NSTextField(wrappingLabelWithString: message)
        label.alignment = .center
        label.font = Theme.displayFont(size: 16)
        label.textColor = Theme.parchment
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32)
        ])
    }

    func writeScreenshot(to url: URL) async throws {
        try await WindowCapture.write(from: renderer, to: url)
    }
}
