// The located install, the settings read from it, and the world data loaded
// from it. Every launch mode builds its game view from one context, so World
// and Asset Browser share one root.

import AppKit
import Metal
import OpenSkyAssetCache
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyLoading
import OpenSkyMenus
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyWorldInterface

final class GameLaunchContext {
    /// What one world load produced. Opening the archives is a load stage too.
    nonisolated struct LoadedWorld {
        let fileSystem: VirtualFileSystem
        let session: CellSession?
    }

    nonisolated private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "GameData"
    )

    private(set) var gameDataRoot: GameDataRoot?
    private(set) var virtualFileSystem: VirtualFileSystem?
    /// Built by `load`, handed to the next game view, which owns it from then on.
    private var cellSession: CellSession?
    private var worldLoadReport: WorldLoadReport?
    /// The app start so far; `load` adds the world load to it.
    var startMarks = AppStartMarks()
    private(set) var gameDataErrorMessage: String?
    /// Set before `load` when a benchmark tour will run, so its arrivals report asset phases.
    var benchmarkLoadPhases: LoadPhaseRecorder?
    private var localizationLanguage = LocalizationLanguageSnapshot(
        language: LocalizationLanguageSettings.fallback,
        source: "English fallback"
    )
    private let terrainLODConfigurationStore = TerrainLODConfigurationStore(
        snapshot: TerrainLODConfigurationSnapshot(
            configuration: .fallback,
            source: "safe defaults"
        )
    )

    /// Fail-loud game data probe (AGENTS.md "Loading game data"): missing or
    /// invalid install -> log + in-window message. No bundled fallback exists.
    func resolve() {
        gameDataRoot = nil
        virtualFileSystem = nil
        cellSession = nil
        worldLoadReport = nil
        gameDataErrorMessage = nil
        do {
            let root = try GameDataLocator.locate()
            gameDataRoot = root
            let source = String(describing: root.source)
            let path = root.dataURL.path(percentEncoded: false)
            Self.logger.info(
                "Game data located (\(source, privacy: .public)): \(path, privacy: .public)"
            )
        } catch {
            let message = error.localizedDescription
            Self.logger.error("Game data missing: \(message, privacy: .public)")
            gameDataErrorMessage = message
        }
        localizationLanguage = LocalizationLanguageSettings.load(root: gameDataRoot)
        terrainLODConfigurationStore.replace(with: TerrainLODSettings.load(
            root: gameDataRoot, settings: PlayerSettingsFile.savedData()
        ))
    }

    /// Opens the archives and builds the world data of the resolved root off the
    /// main actor. Without a root there is nothing to load, so `completion` runs at once.
    func load(
        with loader: WorldLoader,
        onUpdate: @escaping (WorldLoadTimeline, Duration) -> Void,
        completion: @escaping () -> Void
    ) {
        guard let root = gameDataRoot else {
            completion()
            return
        }
        let settings = PlayerSettingsStore(persistence: try? PlayerSettingsFile.defaultFile())
        LoadOptimisations.activate(LoadOptimisations(settings: settings))
        let request = WorldLoadRequest(
            root: root,
            language: localizationLanguage.language,
            configurationStore: terrainLODConfigurationStore,
            cacheSettings: AssetCacheSettings(store: settings),
            decodesInParallel: settings.bool(.parallelDecode),
            loadPhases: benchmarkLoadPhases
        )
        var marks = startMarks
        marks.worldLoadStarted = Date()
        loader.start(
            work: { progress in try await Self.loadWorld(request, progress: progress) },
            onUpdate: onUpdate,
            completion: { [weak self, weak loader] world in
                self?.virtualFileSystem = world.fileSystem
                self?.cellSession = world.session
                marks.worldLoadFinished = Date()
                self?.worldLoadReport = loader.map {
                    WorldLoadReport(timeline: $0.timeline, total: $0.elapsed, marks: marks)
                }
                completion()
            }
        )
    }

    func makeGameViewController() -> GameViewController {
        ViewBuilder(owner: self).makeGameViewController()
    }

    /// A failure logs [ERROR] and loads no session, and the game view falls back
    /// to `DemoScene`. Only a cancel throws.
    @concurrent
    nonisolated private static func loadWorld(
        _ request: WorldLoadRequest, progress: WorldLoadProgress
    ) async throws -> sending LoadedWorld {
        let (root, cacheSettings) = (request.root, request.cacheSettings)
        let vfs = try progress.measure(.archives) { VirtualFileSystem(root: root) }
        logger.info("VFS ready: \(vfs.archiveCount, privacy: .public) archives in load order")
        let cache = try progress.measure(.assetCache) {
            openAssetCache(settings: cacheSettings, files: vfs, root: root)
        }
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsFamily(.metal4) else {
            return LoadedWorld(fileSystem: vfs, session: nil)
        }
        // The control exists whenever the cache does.
        let fastLoad = cache.map { _ in
            FastTextureLoadControl(
                isEnabled: cacheSettings.directLoad.loadsTextures,
                loadsMeshes: cacheSettings.directLoad.loadsMeshes,
                readsExternalDisks: cacheSettings.directLoad.allDisks
            )
        }
        do {
            let session = try await CellProviderIndexes.loadSession(
                root: root,
                fileSystem: vfs,
                device: device,
                localizationLanguage: request.language,
                terrainLODConfigurationStore: request.configurationStore,
                progress: progress,
                assetCache: cache,
                fastLoad: fastLoad,
                decodesInParallel: request.decodesInParallel,
                loadPhases: request.loadPhases
            )
            return LoadedWorld(fileSystem: vfs, session: session)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let reason = String(describing: error)
            logger.error(
                "[ERROR] cell provider setup failed, using demo scene: \(reason, privacy: .public)"
            )
            return LoadedWorld(fileSystem: vfs, session: nil)
        }
    }

    /// A folder the location check refuses logs [ERROR], and the game reads the originals.
    nonisolated private static func openAssetCache(
        settings: AssetCacheSettings, files: VirtualFileSystem, root: GameDataRoot
    ) -> AssetCacheReader? {
        do {
            return try AssetCacheReader.open(
                settings: settings,
                files: files,
                gameInstall: root.installURL
            )
        } catch {
            let reason = String(describing: error)
            logger.error("[ERROR] optimised files not opened: \(reason, privacy: .public)")
            return nil
        }
    }
}

/// What the world load reads, taken on the main actor before the load starts.
nonisolated private struct WorldLoadRequest: Sendable {
    let root: GameDataRoot
    let language: String
    let configurationStore: TerrainLODConfigurationStore
    let cacheSettings: AssetCacheSettings
    let decodesInParallel: Bool
    let loadPhases: LoadPhaseRecorder?
}

extension GameLaunchContext {
    /// Builds the game view controller.
    struct ViewBuilder {
        let owner: GameLaunchContext
    }
}

extension GameLaunchContext.ViewBuilder {
    func makeGameViewController() -> GameViewController {
        let controller = GameViewController()
        controller.cellSession = owner.cellSession
        controller.worldLoadReport = owner.worldLoadReport
        controller.benchmarkLoadPhases = owner.benchmarkLoadPhases
        owner.cellSession = nil
        controller.startupErrorMessage = owner.gameDataErrorMessage
        controller.terrainLODConfigurationStore = owner.terrainLODConfigurationStore
        controller.soundMixTimings = owner.gameDataRoot.map { root in
            SoundMixTimings(ini: INISettings.load(
                candidates: TerrainLODSettings.iniCandidates(installURL: root.installURL)
            ))
        } ?? SoundMixTimings()
        controller.frameTimeSmoothing = owner.gameDataRoot.map { root in
            FrameTimeSmoothing(ini: INISettings.load(
                candidates: TerrainLODSettings.iniCandidates(installURL: root.installURL)
            ))
        } ?? FrameTimeSmoothing()
        controller.skinDecalsPerActor = owner.gameDataRoot.map { root in
            SkinDecalRuntime.perActorLimit(in: INISettings.load(
                candidates: TerrainLODSettings.iniCandidates(installURL: root.installURL)
            ))
        } ?? SkinDecalRuntime.defaultPerActorLimit
        controller.pathfindingSettings = owner.gameDataRoot.map { root in
            PathfindingSettings(ini: INISettings.load(
                candidates: TerrainLODSettings.iniCandidates(installURL: root.installURL)
            ))
        } ?? PathfindingSettings()
        controller.powerAttackHoldDelay = owner.gameDataRoot.map { root in
            PowerAttackSettings.holdDelay(in: INISettings.load(
                candidates: TerrainLODSettings.iniCandidates(installURL: root.installURL)
            ))
        } ?? PowerAttackSettings.vanilla.holdDelay
        controller.settingsCatalog = owner.gameDataRoot.map { root in
            PlayerSettingsCatalog.vanilla.applyingINIDefaults(INISettings.load(
                candidates: PlayerSettingsCatalog.iniCandidates(installURL: root.installURL)
            ))
        } ?? .vanilla
        // Both loaders run on first use, not here, because they walk the VFS.
        if let vfs = owner.virtualFileSystem {
            let language = owner.localizationLanguage.language
            controller.swfMovies.language = language
            controller.swfMovies.fileSystem = vfs
            controller.menuTextLoader = { LocalizedLabels.load(vfs: vfs, language: language) }
            controller.controlMapLoader = {
                try ControlMapFile(data: vfs.contents(forPath: ControlMapFile.path))
            }
            controller.keyNamesLoader = {
                try? KeyboardNameTable(data: vfs.contents(forPath: KeyboardNameTable.path))
            }
            // Audio picker and playback source.
            controller.audioFileSystem = vfs
            // UI text. Records from another plugin read through `scoped(to:)`.
            controller.localizedStringsLoader = {
                LocalizedStrings(
                    vfs: vfs,
                    pluginName: "Skyrim.esm",
                    language: language
                )
            }
        }
        return controller
    }
}
