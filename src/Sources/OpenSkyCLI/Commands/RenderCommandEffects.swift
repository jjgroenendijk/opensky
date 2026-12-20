// `render` effect flags: the image-space pass, a forced IMGS, a running IMAD, a
// membrane on the first actor, and a forced weather with its SPGD rain. They make
// the A/B captures of docs/skyrim/rendering/image-space.md and visual-effects.md.

import Foundation
import OpenSkyCells
import OpenSkyCLIArguments
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldInterface
import simd

struct EffectCaptureOptions {
    var imageSpaceOff = false
    var toneMappingOff = false
    var imageSpace: String?
    var modifier: String?
    var modifierAt: Float = 0
    var membrane: String?
    var weather: String?
    var frames = 1
    var faceSun = false
    var shadingOff: [SurfaceShadingSetting] = []
    var settings: [PlayerSettingID: Double] = [:]

    var needsRecords: Bool {
        imageSpace != nil || modifier != nil || membrane != nil || weather != nil
    }

    static func parse(_ arguments: EffectCaptureArguments) throws -> Self {
        var options = Self()
        options.imageSpaceOff = arguments.imageSpaceOff
        options.toneMappingOff = arguments.toneMappingOff
        options.imageSpace = arguments.imgs
        options.modifier = arguments.imad
        options.modifierAt = arguments.imadAt
        options.membrane = arguments.membrane
        options.weather = arguments.weather
        options.frames = arguments.frames
        options.faceSun = arguments.faceSun
        options.shadingOff = try shadingSettings(arguments.shadingOff)
        for pair in arguments.settings?.items ?? [] {
            do {
                let (id, value) = try BenchmarkRequest.parseSetting(String(pair))
                options.settings[PlayerSettingID(id)] = value
            } catch {
                throw CLIError.usage("--set: \(error)")
            }
        }
        return options
    }

    static func shadingSettings(_ value: CommaList?) throws -> [SurfaceShadingSetting] {
        guard let value else { return [] }
        if value.items == ["all"] {
            return SurfaceShadingSetting.allCases
        }
        return try value.items.map { name in
            guard let setting = SurfaceShadingSetting(rawValue: String(name)) else {
                let names = SurfaceShadingSetting.allCases.map(\.rawValue).joined(separator: ", ")
                throw CLIError.usage("--shading-off expects all or some of: \(names)")
            }
            return setting
        }
    }
}

/// The actor a membrane capture covers and the camera that frames it.
struct MembraneSubject {
    let owner: UInt32
    let camera: SceneCamera

    /// The first actor placement in `scene`, framed from about two meters away.
    init?(scene: RenderScene) {
        let actor = (scene.opaque + scene.alphaTested)
            .filter { $0.layer == .actors }
            .flatMap(\.instances)
            .first { $0.owner != 0 }
        guard let actor else { return nil }
        let feet = SIMD3<Float>(
            actor.modelMatrix.columns.3.x,
            actor.modelMatrix.columns.3.y,
            actor.modelMatrix.columns.3.z
        )
        owner = actor.owner
        camera = SceneCamera.framing(bounds: (
            min: feet - SIMD3(50, 50, 0), max: feet + SIMD3(50, 50, 130)
        ))
    }
}

/// Where a capture's records come from, and the actor a membrane covers.
struct EffectCaptureScene {
    let context: CLIContext
    let builder: CellSceneBuilder
    let worldspace: String
    let membraneOwner: UInt32?
}

/// The weather, image space, membranes, and sun of an effect capture.
enum RenderEffects {
    /// Turns `camera` toward the sun the weather placed, with the sun off the centre so
    /// the flare ghosts spread along the screen.
    static func faceSun(_ gameSession: GameSession, from camera: SceneCamera) {
        guard let sky = gameSession.sky.celestialSky, sky.sunAlpha > 0 else {
            print("[WARNING] face sun: no sun above the horizon; pass --weather and a day hour")
            return
        }
        let toSun = simd_normalize(sky.sunDirection)
        let right = simd_normalize(simd_cross(toSun, SIMD3(0, 0, 1)))
        let look = simd_normalize(toSun + right * 0.25 - SIMD3(0, 0, 0.15))
        gameSession.didReplaceCamera(SceneCamera(
            eye: camera.eye, target: camera.eye + look * 1000,
            sunDirection: camera.sunDirection, sunColor: camera.sunColor,
            ambientColor: camera.ambientColor
        ))
        print("[INFO] face sun: camera turned to the sun at \(toSun)")
    }

    /// Applies `options` to a renderer built for one capture.
    static func applyEffects(
        _ options: EffectCaptureOptions, to gameSession: GameSession, scene: EffectCaptureScene
    ) throws {
        let renderer = gameSession.renderer
        let file = scene.builder.file
        if !options.settings.isEmpty {
            let store = PlayerSettingsStore(persistence: nil)
            for (id, value) in options.settings {
                store.set(id, to: value)
            }
            gameSession.applyGraphicsSettings(store)
        }
        gameSession.imageSpace.passEnabled = !options.imageSpaceOff
        gameSession.imageSpace.toneMapping.enabled = !options.toneMappingOff
        for setting in options.shadingOff {
            renderer.shadingTerms.subtract(setting.term)
        }
        guard options.needsRecords else { return }
        let records = EffectRecordStore(
            plugins: ActivePluginFiles.load(root: scene.context.root, baseFile: file)
        )
        gameSession.sky.imageSpaceLinks = ImageSpaceLinks(
            records: records,
            weatherPlugin: FormIDResolver.loadOrderSpaceName
        )
        try applyWeather(
            options.weather, to: gameSession,
            loadOrder: scene.builder.previewPlaces.pluginLoadOrder,
            worldspace: scene.worldspace
        )
        try gameSession.weatherSteps.attachOffscreenSky(
            loadOrder: scene.builder.previewPlaces.pluginLoadOrder,
            fileSystem: scene.context.makeFileSystem()
        )
        if let name = options.imageSpace {
            guard let space = records.imageSpaces.record(editorID: name) else {
                throw CLIError.failure("no IMGS \(name)")
            }
            gameSession.imageSpace.forcedBaseline = ResolvedImageSpace(
                key: ReferenceKey(resolved: space.id), record: space.record
            )
        }
        if let name = options.modifier {
            guard let adapter = records.imageSpaceAdapters.record(editorID: name) else {
                throw CLIError.failure("no IMAD \(name)")
            }
            gameSession.imageSpace.modifiers.start(
                adapter.record,
                key: ReferenceKey(resolved: adapter.id)
            )
            // Each rendered frame ages it by 1/30 s too.
            gameSession.imageSpace.modifiers
                .advance(options.modifierAt - Float(options.frames) / 30)
        }
        if let name = options.membrane {
            try applyMembrane(name, records: records, owner: scene.membraneOwner, to: renderer)
        }
    }

    private static func applyWeather(
        _ name: String?, to gameSession: GameSession, loadOrder: LoadOrderPlugins,
        worldspace: String
    ) throws {
        guard let system = WeatherSystem(loadOrder: loadOrder, worldspaceEditorID: worldspace)
        else { return }
        gameSession.weather = system
        guard let name else { return }
        guard let weather = system.store.weathers.values.first(where: { $0.editorID == name })
        else {
            throw CLIError.failure("no WTHR \(name)")
        }
        system.forceWeather(weather.formID, transition: .instant)
    }

    private static func applyMembrane(
        _ name: String, records: EffectRecordStore, owner: UInt32?, to renderer: Renderer
    ) throws {
        guard let shader = records.effectShaders.record(editorID: name) else {
            throw CLIError.failure("no EFSH \(name)")
        }
        guard let look = MembraneLook(shader: shader.record) else {
            throw CLIError.failure("EFSH \(name) has no membrane")
        }
        guard let owner else { throw CLIError.failure("no actor in the scene for --membrane") }
        let peak = max(look.fill.fadeIn, look.edge.fadeIn) + 0.01
        try renderer.setMembranes([look.draw(on: .actor(owner), at: peak)])
    }
}

/// The effect state a render prints after its frame.
enum RenderEffectsReadout {
    /// One evidence line per capture, so a log shows what the frame held.
    static func printEffectState(_ gameSession: GameSession) {
        let renderer = gameSession.renderer
        let state = gameSession.imageSpace
        let current = state.current
        let modifiers = state.modifiers.instances.map(\.name).joined(separator: ", ")
        let precipitation = renderer.precipitation.snapshot
        let baseline = state.forcedBaseline.map { $0.record.editorID ?? "?" }
            ?? state.baseline.dominantName
        print(
            "[INFO] image space: pass \(state.passEnabled ? "on" : "off"), "
                + "baseline \(baseline), "
                + "modifiers [\(modifiers)], saturation \(current.saturation), "
                + "brightness \(current.brightness), tint \(current.tint), "
                + EffectsReadout.toneMapping(
                    state.toneMapping, eye: renderer.eyeAdaptation, hdr: current.hdr
                ).lowercased()
        )
        print(
            "[INFO] effects: membranes drawn \(renderer.effects.lastMembraneDraws), "
                + "weather \(gameSession.weather?.currentWeatherEditorID ?? "none"), "
                + "rain drawn \(precipitation.rainLiveCount), "
                + "snow drawn \(precipitation.snowLiveCount), "
                + "spgd [\(precipitation.records.joined(separator: "; "))]"
        )
        if let sky = gameSession.sky.celestialSky {
            let moons = sky.moons
                .map { "\($0.moon.rawValue) \($0.phase.textureSuffix) \($0.alpha)" }
            let auroras = sky.auroras.map { "\($0.model) \($0.alpha)" }
            print(
                "[INFO] sky: sun \(sky.sunDirection) alpha \(sky.sunAlpha), "
                    + "light \(sky.lightDirection), moons [\(moons.joined(separator: ", "))], "
                    + "auroras [\(auroras.joined(separator: ", "))], "
                    + "drawn \(renderer.skyCelestial?.drawnObjectCount ?? 0), "
                    + "failed \(renderer.skyCelestial?.failedPaths ?? [])"
            )
        }
        let flowMaps = renderer.waterFlowMaps()
            .map { "\($0.path) \($0.loaded ? "loaded" : "missing")" }
        print(
            "[INFO] water: \(renderer.scene.water.count) planes, "
                + "flow maps [\(flowMaps.joined(separator: ", "))], "
                + "cube maps [\(renderer.waterCubeMaps().map(\.path).joined(separator: ", "))], "
                + "failed \(renderer.recordTextures?.failedPaths ?? [])"
        )
    }
}

/// The settings file a render saves for the app to read.
enum RenderSettingsFile {
    /// The saved settings file with `overrides` set over it; nil keeps the INI defaults.
    static func savedSettings(overriddenBy overrides: [PlayerSettingID: Double]) -> Data? {
        let saved = PlayerSettingsFile.savedData()
        guard !overrides.isEmpty else { return saved }
        let catalog = PlayerSettingsCatalog.vanilla
        var model = saved.flatMap { try? PlayerSettingsModel(decoding: $0, catalog: catalog) }
            ?? PlayerSettingsModel()
        for (id, value) in overrides {
            model.set(id, to: value, in: catalog)
        }
        return model.encoded()
    }
}
