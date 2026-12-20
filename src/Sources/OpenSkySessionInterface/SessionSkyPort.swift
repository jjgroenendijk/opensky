import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyGameData
import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The resolved weather, sky, fog, and script particles. Part of `GameSessionPort`.
public protocol SessionSkyPort: AnyObject {
    var celestialSky: CelestialSky? { get }
    /// The sky mode of the player's cell (docs/skyrim/sky/modes.md).
    var skyMode: CellSkyMode { get }
    var currentResolvedWeather: ResolvedWeather? { get }
    /// The weather's sounds, thunder, flash, visual effects, and sky statics, as text.
    var weatherEventReadout: [String: String] { get }
    var interiorFogOverride: InteriorFogOverride? { get set }
    var scriptParticles: ScriptParticleGeometry { get set }
    var imageSpaceLinks: ImageSpaceLinks? { get }
    var roomLighting: RoomLightingBlend { get }
}
