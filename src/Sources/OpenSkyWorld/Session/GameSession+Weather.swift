// The per-frame weather advance, between the world simulation and the animation step,
// and the image space that follows the weather or the interior cell.

public import OpenSkyCells
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWeather
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Where the session finds effect records (`IMGS`, `SPGD`), and the cell link an
/// interior names.
extension GameSession.WeatherSteps {
    /// The session's weather and its cloud layers. Without weather data the renderer
    /// keeps its procedural sky.
    public func attachWeather(from provider: WorldDataStores?) throws {
        session.weather = provider?.weatherSystem
        if let provider {
            session.sky.skySettings = SkySettings.resolve(store: provider.gameSettings)
        }
        session.weather?.transitionAcceleration = session.sky.skySettings.weatherTransAccel
        if let files = provider?.scriptFileSystem {
            session.renderer.skyClouds = try SkyClouds(
                fileSystem: files,
                device: session.renderer.device
            )
            session.renderer.skyCelestial = try SkyCelestial(
                fileSystem: files,
                device: session.renderer.device
            )
            session.renderer.recordTextures = try RecordTextures(
                fileSystem: files, device: session.renderer.device
            )
            session.renderer.worldMapClouds = WorldMapClouds(
                fileSystem: files, device: session.renderer.device
            )
        }
    }

    /// The clouds and sky objects of an offscreen frame, loaded at once, with the
    /// sky settings of `loadOrder`.
    public func attachOffscreenSky(
        loadOrder: LoadOrderPlugins, fileSystem: any GameFileSource
    ) throws {
        session.sky.skySettings = SkySettings.resolve(store: GameSettingStore(
            plugins: loadOrder.plugins.map { ($0.name, $0.file) }
        ))
        let device = session.renderer.device
        session.renderer.skyClouds = try SkyClouds(
            fileSystem: fileSystem,
            device: device,
            immediate: true
        )
        session.renderer.skyCelestial = try SkyCelestial(
            fileSystem: fileSystem, device: device, immediate: true
        )
        session.renderer.recordTextures = try RecordTextures(
            fileSystem: fileSystem, device: device, immediate: true
        )
        session.renderer.worldMapClouds = WorldMapClouds(
            fileSystem: fileSystem, device: device, immediate: true
        )
    }
}

extension GameSession.WeatherSteps {
    /// Advances weather and caches this frame's resolve; nil without a weather system.
    /// Fades and rerolls count game hours, so a fixed clock (offscreen, CLI) holds both.
    public func updateWeather(deltaTime: Float) {
        defer { updateImageSpace(deltaTime: deltaTime) }
        guard session.sky.weatherEnabled, let weather = session.weather else {
            session.sky.currentResolvedWeather = nil
            session.sky.celestialSky = nil
            session.sky.moonTracks.swapsAtOnce = true
            session.renderer.regionEmittance = RegionEmittance()
            session.sky.precipitationDraws = session.sky.imageSpaceLinks == nil ? nil : []
            session.sky.leadingPrecipitation = nil
            session.sky.rainRippleStrength = 0
            return
        }
        weather.cloudSpeedMax = session.sky.skySettings.weatherCloudSpeedMax
        let elapsed = session.clockSteps.consumeElapsedGameHours()
        if session.sky.skyMode == .none {
            weather.holdStill(hour: session.timeOfDay, elapsedGameHours: elapsed)
        } else {
            weather.update(hour: session.timeOfDay, elapsedGameHours: elapsed)
        }
        session.renderer.regionEmittance = RegionEmittance(
            colours: weather.regionEmittance(
                for: session.renderer.emittanceRegions, hour: session.timeOfDay
            ),
            transition: weather.emittanceTransition
        )
        session.sky.currentResolvedWeather = weather.resolvedWeather
        updateWeatherAudio(deltaTime: deltaTime, weather: weather)
        updateSkyStatics(weather: weather)
        let celestial = celestialSky(of: weather)
        session.sky.celestialSky = session.showsWorldMapSky ? celestial?.withoutSun() : celestial
        if let links = session.sky.imageSpaceLinks {
            session.sky.precipitationDraws = weather.precipitationDraws(
                in: links.records, plugin: links.weatherPlugin
            )
            session.sky.leadingPrecipitation = weather.leadingPrecipitation(
                in: links.records, plugin: links.weatherPlugin
            )
        }
        session.sky.rainRippleStrength = weather.rainRippleStrength
        applyScriptParticles(deltaTime: deltaTime)
    }

    /// Steps the moons, then places the sky; nil without a resolved weather. The moons
    /// stand still under a roof, and show a new phase at once on the way out
    /// (docs/skyrim/sky/celestial-sky.md#moons).
    private func celestialSky(of weather: WeatherSystem) -> CelestialSky? {
        guard let resolved = session.sky.currentResolvedWeather else {
            session.sky.moonTracks.swapsAtOnce = true
            return nil
        }
        let time = (hour: session.timeOfDay, daysPassed: session.gameTime.clock.daysPassed)
        session.sky.moonTracks.advance(
            to: time, climate: weather.climate, settings: session.sky.skySettings,
            starsHidden: simd_reduce_max(resolved.stars) <= 0.001
        )
        return weather.celestialSky(
            hour: time.hour, daysPassed: time.daysPassed, settings: session.sky.skySettings,
            moonTracks: session.sky.moonTracks
        )
    }

    public func updateWeatherFromWallClock() {
        let delta = session.sky.weatherClock.advance(
            to: session.renderer.wallClock.now,
            paused: session.worldSimPaused
        )
        updateWeather(deltaTime: delta)
    }

    /// A script's `SPGD` draws beside the weather's records, its density times its fade,
    /// and adds its rain or snow to the weather's.
    private func applyScriptParticles(deltaTime: Float) {
        session.sky.scriptParticles.advance(deltaTime)
        guard let record = session.sky.scriptParticles.record else { return }
        if let particles = PrecipitationParticles(record: record) {
            let script = PrecipitationDraw(
                particles: particles,
                density: particles.density * session.sky.scriptParticles.strength
            )
            session.sky.precipitationDraws = PrecipitationDraw.merged(
                (session.sky.precipitationDraws ?? []) + [script]
            )
        }
        if var resolved = session.sky.currentResolvedWeather {
            resolved.precipitation = session.sky.scriptParticles.adding(to: resolved.precipitation)
            session.sky.currentResolvedWeather = resolved
        }
    }

    /// While a fade overlay is open, the player's input is dropped, not queued, unless the
    /// player has a vehicle link
    /// (docs/skyrim/camera/vehicle-camera.md#looking-around-while-seated).
    public var fadeHoldsPlayerInput: Bool {
        session.imageSpace.isFadeOverlayOpen && !session.playerHasVehicleLink()
    }

    /// A load or a new game drops the fade and the particles a script left running.
    public func clearScriptScreenEffects() {
        session.imageSpace.screenFade = ScreenFade()
        session.imageSpace.transitionFade.close()
        session.afterFadeToBlack = nil
        session.sky.scriptParticles = ScriptParticleGeometry()
        session.sky.moonTracks.swapsAtOnce = true
    }

    /// Ages the running modifiers and resolves the baseline from the interior cell or
    /// the weather blend (docs/skyrim/rendering/image-space.md).
    public func updateImageSpace(deltaTime: Float) {
        updateRoomLighting(deltaTime: deltaTime)
        session.imageSpace.modifiers.advance(deltaTime)
        // The fader runs on the real frame time, so it goes on while a menu pauses the world.
        let realDelta = session.worldSimPaused ? session.lastTransitionDelta : deltaTime
        session.imageSpace.screenFade.advance(realDelta)
        session.advanceTransitionFade(realDelta)
        guard let links = session.sky.imageSpaceLinks else {
            session.imageSpace.baseline = .none
            session.renderer.volumetricLight = .fallback
            return
        }
        session.renderer.volumetricLight = if
            links.interior == nil, session.sky.weatherEnabled,
            let weather = session.weather
        {
            weather.volumetricLight(
                hour: session.timeOfDay, records: links.records, plugin: links.weatherPlugin
            )
        } else {
            .fallback
        }
        let context: ImageSpaceContext = if let interior = links.interior {
            .rooms(session.sky.roomLighting.imageSpaces(cell: interior.imageSpace))
        } else if session.sky.weatherEnabled, let weather = session.weather {
            weather.imageSpaceContext(hour: session.timeOfDay)
        } else {
            .none
        }
        let plugin = links.interior?.plugin ?? links.weatherPlugin
        let baseline = BaselineImageSpaceResolver.resolve(context) {
            links.resolve($0, plugin: plugin)
        }
        let water = session.renderer.cameraWater
        session.imageSpace.baseline = water.underWater
            ? BaselineImageSpaceResolver.underWater(
                baseline,
                water: water.imageSpace.flatMap { links.resolve($0, plugin: links.weatherPlugin) }
            )
            : baseline
    }

    /// The room that holds the camera's near-plane point picks the interior's lighting
    /// (docs/skyrim/formats/placed-references.md#room-lighting).
    private func updateRoomLighting(deltaTime: Float) {
        let camera = session.freeFlyCamera
        let scene = session.renderer.scene
        session.sky.roomLighting.duration = session.sky.skySettings.roomLightingTransitionDuration
        session.sky.roomLighting.advance(
            graph: scene.lighting == nil ? nil : scene.rooms,
            point: camera.position + camera.forward * Renderer.nearPlane,
            seconds: deltaTime
        )
    }
}
