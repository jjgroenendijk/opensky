// Part of the `GameSession` state, held in one object so the session port can name it.

import OpenSkyActorPresentation
import OpenSkyAudio
public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWeather
public import OpenSkyWorldInterface
import simd

/// The resolved weather, sky, fog, and particle state of a session, and their clock.
public final class SessionSky {
    /// A script's fog for the loaded interior; ignored once the scene's lighting changes.
    public var interiorFogOverride: InteriorFogOverride?
    /// This frame's resolved weather (exterior only). nil -> no weather active.
    public internal(set) var currentResolvedWeather: ResolvedWeather?
    /// This frame's sun, moons, stars, and aurora; nil whenever the weather is.
    public internal(set) var celestialSky: CelestialSky?
    /// Where the moons stand and which phase they show; kept for the whole run, not saved.
    public var moonTracks = MoonTracks()
    /// The GMSTs the celestial sky reads; vanilla values until weather is attached.
    public var skySettings = SkySettings.vanilla
    /// The weather's rain and snow records, with a script's; nil until the weather links
    /// are wired.
    public internal(set) var precipitationDraws: [PrecipitationDraw]?
    /// The weather's record that aims the rain occlusion view.
    public internal(set) var leadingPrecipitation: PrecipitationParticles?
    /// How strong the water activators' rain ripples show, 0 to 1.
    public internal(set) var rainRippleStrength: Float = 0
    /// The precipitation a script applied with `ShaderParticleGeometry.Apply`.
    public var scriptParticles = ScriptParticleGeometry()
    /// Data-driven sky/fog/light/wind + precipitation-input A/B.
    public var weatherEnabled = true
    /// The sky mode of the player's cell; the weather stands still with no sky.
    public var skyMode = CellSkyMode.full
    /// Set while the world map camera is in use.
    var worldMap: WorldMapSky?
    /// Wall-clock delta source for the weather runtime, paused in menu mode.
    public var weatherClock = FrameSimClock()
    /// Where the baseline image space comes from; nil leaves the frame ungraded.
    public var imageSpaceLinks: ImageSpaceLinks?
    /// The interior room the camera is in, and the blend into it.
    public internal(set) var roomLighting = RoomLightingBlend()
    /// The loaded references of sky statics with their bases, refreshed after streaming.
    public var skyStaticReferences: [UInt32: FormID] = [:]
    /// The alpha each of them was last given.
    var skyStaticFades = SkyStaticFades()
    /// The weather `NNAM` effects to show now; the effects step attaches them.
    public internal(set) var weatherEffects: [FormID] = []
    /// The weather sounds, the thunder rolls, and the lightning flash.
    public internal(set) var weatherAudio = WeatherAudioState()

    public init() {}
}

/// What the world map saved when its camera started.
struct WorldMapSky {
    let savedWeather: WeatherSystem.SavedState?
}

extension SessionSky {
    public var weatherEventReadout: [String: String] {
        let audio = weatherAudio
        return [
            "sounds": audio.levels.map { level in
                "\(level.sound.description)\(level.isThunder ? " thunder" : "")@"
                    + "\((level.volume * 100).rounded() / 100)"
            }.joined(separator: ", "),
            "thunderStrikes": String(audio.strikes),
            "lastThunder": audio.lastStrike?.description ?? "none",
            "flash": "\((audio.flash.strength * 100).rounded() / 100)",
            "visualEffects": weatherEffects.map(\.description).joined(separator: ", "),
            "skyStatics": String(skyStaticReferences.count)
        ]
    }
}
