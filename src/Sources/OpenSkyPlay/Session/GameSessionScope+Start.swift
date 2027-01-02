// Starts a session scope over its frame session, and answers what the adapters
// read from the app scope through it.

import MetalKit
import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyMagic
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyProgression
import OpenSkyProgressionAdapters
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkyStoryAdapters
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension GameSessionScope {
    /// Starts what the built session runs at once, then opens what the launcher asked for.
    func start() {
        guard let stage else { return }
        effects.applyGraphicsSettings(playerSettings.store)
        hud.buttonName = { [weak playerSettings] event, gamepad in
            playerSettings?.buttonName(forUserEvent: event, gamepad: gamepad)
        }
        hud.start()
        controllerRumble.settings = ShoutRumbleSettings.resolve(store: stage.data.gameSettings)
        controllerRumble.isEnabled = { [store = playerSettings.store] in
            store.bool(.vibration) && store.bool(.gamepadEnabled)
        }
        stage.gameSession.locomotion.waterPushRace = effectsWorld.waterPushRace(of: .player)
        stage.gameSession.locomotion.pickEvent = { [weak idles] action, facts in
            idles?.locomotionEvent(action, for: .player, facts: facts)
        }
        messages.reloadHelpRecords()
        player.requestBody()
        magic.itemUse.grantPlayerSpells()
        scripts.attachPersistentReferences()
        storyWorld.runSessionStart()
        // The engine reads the world's sound records once, so it starts after they load.
        audio.audioEnabled = playerSettings.store.bool(.audioEnabled)
        GameSessionOpening(scope: self).open()
    }

    /// The playback drawing one resident actor, matched by its ACHR.
    func actorPlayback(for key: ReferenceKey) -> ActorAnimationPlayback? {
        guard let actor = streamer.referenceEntry(key: key)?.placedActor else { return nil }
        return renderer?.scene.actorPlayback(for: actor.formID)
    }

    /// The pose one actor's clip holds now, keyed by bone name.
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]? {
        guard let renderer, let playback = actorPlayback(for: key) else { return nil }
        return playback.namedPose(at: renderer.animationTime)
    }
}

// MARK: - The app scope's services

extension GameSessionScope {
    var renderer: Renderer? {
        gameSession?.renderer
    }

    var screen: any GameScreen {
        services.screen
    }

    var cameraInput: CameraInputState {
        services.cameraInput
    }

    var simulationClock: SteppedWallClock {
        services.simulationClock
    }

    var menuMode: MenuModeController {
        services.menuMode
    }

    var swfMovies: SWFMovieSource {
        services.swfMovies
    }

    var localizedStringsLoader: (() -> LocalizedStrings)? {
        services.localizedStringsLoader
    }

    var audioFileSystem: (any GameFileSource)? {
        services.audioFileSystem
    }

    var menuTextLoader: (() -> LocalizedLabels)? {
        services.menuTextLoader
    }

    var controlMapLoader: (() throws -> ControlMapFile)? {
        services.controlMapLoader
    }

    var sessionStartTiming: SessionStartTiming {
        services.sessionStart.timing
    }

    var worldLoadReport: WorldLoadReport? {
        services.worldLoadReport
    }

    var benchmarkLoadPhases: LoadPhaseRecorder? {
        services.benchmarkLoadPhases
    }

    var dataRoot: GameDataRoot? {
        services.dataRoot
    }

    var terrainLODConfigurationStore: TerrainLODConfigurationStore {
        services.terrainLODConfigurationStore
    }

    var soundMixTimings: SoundMixTimings {
        services.soundMixTimings
    }
}

extension GameSessionScope {
    var viewCamera: FreeFlyCamera? {
        gameSession?.freeFlyCamera
    }

    var uiScene: OpenSkyRenderCore.UIScene {
        get { gameSession?.uiScene ?? .empty }
        set { gameSession?.uiScene = newValue }
    }

    var audioEnabled: Bool {
        audio.audioEnabled
    }

    func quitApplication() {
        screen.quitGame()
    }

    func quitToMainMenu() {
        systemMenu.close()
        titleMenu.openAfterGame()
    }

    /// The path every key, button, and touch takes into the game.
    var dispatcher: GameInputDispatcher {
        GameInputDispatcher(
            input: cameraInput,
            menuMode: menuMode,
            openJournal: { [weak self] in self?.journalMenu.open() },
            openInventory: { [weak self] in self?.inventoryMenu.open() },
            onCommand: { [weak self] in self?.runCommand($0) },
            locks: playerControlLocks,
            onRefused: { [weak self] in self?.showControlRefusal($0) }
        )
    }

    func runCommand(_ action: GameInputAction) {
        menuRouter.run(action)
    }

    func handleMenuInput(_ event: MenuInputEvent) {
        menuRouter.route(event)
    }

    func handleMenuPointer(_ event: MenuPointerEvent) {
        menuRouter.route(event)
    }
}

extension GameSessionScope: RenderControlWorld {
    var playerSettingsStore: PlayerSettingsStore {
        services.playerSettingsStore
    }

    func refocusGameView() {
        screen.focusGame()
    }
}
