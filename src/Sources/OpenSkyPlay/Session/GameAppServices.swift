// What the app scope lends a game session: the screen, the input, the clock, the
// settings, and the loaders over the install. The session reads these; the app
// scope never holds the session (docs/opensky/decisions/session-scope.md).

import MetalKit
import OpenSkyAudio
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyMenus
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScripting
import OpenSkyWorldInterface
import simd

/// Where Play starts, as the launcher chose it.
struct GameLaunchChoice {
    var startsAtTitleScreen = false
    /// The new game Play starts at a chosen place; nil for the normal start.
    var newGame: LaunchNewGame?
    /// Starts the vanilla opening at once, without the title menu.
    var startsOpening = false
    /// The save the launcher's Continue loads. It wins over `newGame`.
    var continueSlot: String?
}

/// Every default suits a test that builds a session scope without an install.
struct GameAppServices {
    var screen: any GameScreen = NoGameScreen()
    var cameraInput = CameraInputState()
    var simulationClock = SteppedWallClock()
    var menuMode = MenuModeController()
    var swfMovies = SWFMovieSource()
    var playerSettingsStore = PlayerSettingsStore(persistence: nil)
    var keyNamesLoader: () -> KeyboardNameTable? = { nil }
    var localizedStringsLoader: (() -> LocalizedStrings)?
    var audioFileSystem: (any GameFileSource)?
    var menuTextLoader: (() -> LocalizedLabels)?
    var controlMapLoader: (() throws -> ControlMapFile)?
    var sessionStart = SessionStartRecorder(wallClock: Date.init)
    var worldLoadReport: WorldLoadReport?
    var benchmarkLoadPhases: LoadPhaseRecorder?
    var terrainLODConfigurationStore = TerrainLODConfigurationStore(
        snapshot: TerrainLODConfigurationSnapshot(configuration: .fallback, source: "safe defaults")
    )
    var soundMixTimings = SoundMixTimings()
    var launch = GameLaunchChoice()
    var dataRoot: GameDataRoot?
    var scriptLogs = ScriptLogBook()

    var headTrackingINI: HeadTrackingINI {
        dataRoot.map { root in
            HeadTrackingINI(ini: INISettings.load(
                candidates: TerrainLODSettings.iniCandidates(installURL: root.installURL)
            ))
        } ?? HeadTrackingINI()
    }
}
