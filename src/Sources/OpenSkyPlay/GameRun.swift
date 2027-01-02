// One run of the game in a view: the loaded world, the draw loop, and the session scope.
// The Mac window and the phone screen both start the game through it. Without game data
// the renderer draws `DemoScene`.

import Foundation
public import MetalKit
import OpenSkyActorPresentation
public import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyLoading
public import OpenSkyMenuAdapters
public import OpenSkyMenus
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyShaders
import OpenSkyWorld
public import OpenSkyWorldInterface
import simd

/// Why the game view shows a message instead of the game.
public struct GameStartFailure: Error, Equatable {
    public let message: String
}

public final class GameRun {
    /// Why there is no world to load, such as a missing install.
    public internal(set) var startupErrorMessage: String?
    var launch = GameLaunchChoice()

    /// Loaded off the main actor before the view loads, on the system default
    /// device the view also uses. Nil falls back to `DemoScene`.
    var cellSession: CellSession?
    /// The stage times of the load that built `cellSession`.
    public internal(set) var worldLoadReport: WorldLoadReport?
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
    /// DistantLODBuilder.
    var terrainLODConfigurationStore = TerrainLODConfigurationStore(
        snapshot: TerrainLODConfigurationSnapshot(
            configuration: .fallback,
            source: "safe defaults"
        )
    )

    /// The draw loop: the simulation and the renderer it drives.
    private(set) var gameSession: GameSession?
    /// Every object of the loaded game. Nil without game data.
    private(set) var session: GameSessionScope?
    /// Runs once the session exists, such as to start a benchmark tour. The
    /// view can load before the shell sets it, so it also runs on a set.
    public var onSessionStart: ((GameRun) -> Void)? {
        didSet {
            if session != nil {
                onSessionStart?(self)
            }
        }
    }

    public var renderer: Renderer? {
        gameSession?.renderer
    }

    /// Input shared with the renderer; the screen writes it, the renderer drains it each frame.
    public let cameraInput = CameraInputState()
    /// The clock every frame clock reads. Agent control freezes and steps it.
    let simulationClock = SteppedWallClock()

    /// Set while the screen of the game is away.
    var screenPause: ScreenPause?

    /// How much less the game draws than the settings ask, on a hot phone.
    public internal(set) var loadRelief = LoadRelief.none
    /// The texture budget setting the renderer's budget came from.
    lazy var textureBudgetChoice = playerSettingsStore.value(.textureBudget)

    /// Entering menu mode pauses the world sim and drops held world input.
    public let menuMode = MenuModeController()

    /// Builds the plugin's string tables over the located install; nil without game data, and
    /// the journal then shows editor IDs. Called once, lazily, because it walks the VFS.
    var localizedStringsLoader: (() -> LocalizedStrings)?

    /// Resource lookup over the install; nil without game data.
    var audioFileSystem: (any GameFileSource)?
    /// The SWF movie loader.
    let swfMovies = SWFMovieSource()

    /// The INI defaults under the player's own values.
    var settingsCatalog = PlayerSettingsCatalog.vanilla
    public internal(set) lazy var playerSettingsStore = PlayerSettingsStore(
        catalog: settingsCatalog, persistence: attempt { try PlayerSettingsFile.defaultFile() }
    )
    var keyNamesLoader: () -> KeyboardNameTable? = { nil }
    /// `interface\translations` for the `$` keys movies show; nil without game data.
    var menuTextLoader: (() -> LocalizedLabels)?
    var controlMapLoader: (() throws -> ControlMapFile)?
    /// The data root agent control reports and teleports load plugins from.
    var dataRoot: GameDataRoot?
    /// The files of the script log. They stay open over a load, and close with the game.
    private lazy var scriptLogs = ScriptLogBook(
        options: dataRoot.map { root in
            ScriptLogOptions(ini: INISettings.load(
                candidates: TerrainLODSettings.iniCandidates(installURL: root.installURL)
            ))
        } ?? ScriptLogOptions(),
        files: ScriptLogDisk(folder: ScriptLogDisk.defaultFolder),
        now: { Date() },
        calendar: Calendar(identifier: .gregorian)
    )

    public init() {}

    /// Builds the renderer on `view`, and the session over the loaded world. Call it once.
    public func start(in view: MTKView, screen: any GameScreen) throws(GameStartFailure) {
        scriptLogs.start()
        if let startupErrorMessage {
            throw GameStartFailure(message: startupErrorMessage)
        }
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsFamily(.metal4) else {
            throw GameStartFailure(message: "OpenSky requires a GPU with Metal 4 support.")
        }
        view.device = device

        // With game data the renderer starts empty and streams cells in;
        // without it the renderer shows `DemoScene`.
        let loaded = cellSession.take()
        Renderer.prepareColorTarget(of: view)
        do {
            let gameSession = try makeGameSession(in: view, device: device, world: loaded?.data)
            self.gameSession = gameSession
            if let loaded {
                startSession(loaded, gameSession: gameSession, screen: screen)
            }
            sessionStart.waitForFirstFrame()
            gameSession.frameSteps.register(.sessionStartTiming) { [weak sessionStart] _ in
                sessionStart?.frameDidDraw()
            }
        } catch {
            throw GameStartFailure(message: "Renderer setup failed: \(error)")
        }
    }

    /// Stops the draw loop of a game that is leaving its view, and closes its logs.
    public func finish(in view: MTKView?) {
        view?.isPaused = true
        scriptLogs.finish()
    }

    private func makeGameSession(
        in view: MTKView, device: any MTLDevice, world: WorldDataStores?
    ) throws -> GameSession {
        let gameSession = try sessionStart.measure(.renderer) {
            try GameSession(
                view: view,
                scene: world != nil ? RenderScene(instances: []) : nil,
                camera: nil,
                input: cameraInput,
                movementConfiguration: world?.movementConfiguration ?? .synthetic,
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
        let renderer = gameSession.renderer
        gameSession.applyGraphicsSettings(playerSettingsStore)
        _ = textureBudgetChoice
        gameSession.timeOfDay = TimeOfDaySettings.load()
        gameSession.powerAttackHoldDelay = powerAttackHoldDelay
        // One frame time for every clock that steps the world, as in the game: a
        // cart's body on the camera clock must not drift from its horse.
        gameSession.worldSimClock.smoothing = frameTimeSmoothing
        gameSession.gameTime.frameClock.smoothing = frameTimeSmoothing
        gameSession.cameraClock.smoothing = frameTimeSmoothing
        renderer.animationClock.smoothing = frameTimeSmoothing
        try gameSession.weatherSteps.attachWeather(from: world)
        renderer.mtkView(view, drawableSizeWillChange: view.drawableSize)
        view.delegate = renderer
        return gameSession
    }

    private func startSession(
        _ loaded: CellSession, gameSession: GameSession, screen: any GameScreen
    ) {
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
            services: appServices(screen: screen),
            parts: GameSessionScopeFactories.init(scope:)
        )
        self.session = session
        session.titleSequence.frameClock.smoothing = frameTimeSmoothing
        sessionStart.measure(.systems) {
            session.start()
        }
        session.effects.skinDecalsPerActor = skinDecalsPerActor
        onSessionStart?(self)
        if playerSettingsStore.bool(.frameProfiler) {
            recordFrameProfile(true)
        }
    }

    private func appServices(screen: any GameScreen) -> GameAppServices {
        GameAppServices(
            screen: screen,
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
            launch: launch,
            dataRoot: dataRoot,
            scriptLogs: scriptLogs
        )
    }
}

extension GameRun {
    /// Called for each step between the load and the first frame.
    public func reportSessionStart(to report: @escaping (WorldLoadEvent) -> Void) {
        sessionStart.report = report
    }

    /// What agent control and the developer tools drive; nil while no world is loaded.
    public var agentWorld: AgentWorldAdapter? {
        session?.agentWorld
    }

    public var benchmarkWorld: BenchmarkWorldAdapter? {
        session?.benchmarkWorld
    }

    public var menuWorld: MenuWorldAdapter? {
        session?.menuWorld
    }

    public func muteOutput() {
        session?.audio.outputMuted = true
    }

    /// Records into `~/Library/Logs/OpenSky/frame-profile/`, because the app knows no checkout.
    public func recordFrameProfile(_ on: Bool) {
        guard let agentWorld else { return }
        attempt { try agentWorld.perform(.profile(on: on, out: nil)) }
    }
}
