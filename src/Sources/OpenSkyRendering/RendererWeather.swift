// Frame-fog resolution: active exterior weather overrides the fog uniforms, not
// interior lighting or a cover. The weather advance runs in the session
// (`GameSession+Weather.swift`).

import Metal
import OpenSkyRenderCore
import simd

extension Renderer {
    /// The frame's fog uniforms: active exterior weather fog wins, else the
    /// interior CELL/LGTM fog, else disabled (matches the pre-weather default).
    struct FrameFog {
        let nearColor: SIMD3<Float>
        let farColor: SIMD3<Float>
        let distances: SIMD4<Float>
        let enabled: UInt32
    }

    /// Where no sky draws, as in an interior or Blackreach, a gap in the geometry shows
    /// the far fog colour instead of black (docs/opensky/rendering/metal4-renderer.md). A
    /// loading or menu cover stands on black, as in the game.
    static func background(
        fog: FrameFog, drawsSky: Bool, covered: Bool = false
    ) -> MTLClearColor {
        guard !drawsSky, !covered, fog.enabled != 0 else {
            return MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        }
        // The fog colour is a gamma value; the target holds linear colour.
        let colour = SIMD3<Double>(pow(simd_max(fog.farColor, .zero), SIMD3(repeating: 2.2)))
        return MTLClearColor(red: colour.x, green: colour.y, blue: colour.z, alpha: 1)
    }

    /// The frame's fog, and the background colour that follows from it.
    func resolveFrameFog(weatherLight: ResolvedWeather?) -> FrameFog {
        let fog = frameInput.orthographicWidth == nil
            ? Self.resolvedFog(weatherLight: weatherLight, interior: interiorFog)
            : Self.resolvedFog(weatherLight: nil, interior: nil)
        sceneBackground = Self.background(
            fog: fog, drawsSky: drawsWeatherSky, covered: effects.loadingCover != nil
        )
        return fog
    }

    /// The loaded interior's fog, with a script's change when it still applies. A cover
    /// uses only its own fog: the world's would paint an empty cover in its fog colour.
    var interiorFog: FogParameters? {
        if let cover = effects.loadingCover {
            return cover.lighting?.fog
        }
        return frameInput.interiorFog?.fog(for: baseLighting) ?? activeLighting?.fog
    }

    static func resolvedFog(
        weatherLight: ResolvedWeather?,
        interior: FogParameters?
    ) -> FrameFog {
        if let weather = weatherLight, weather.fogEnabled {
            return FrameFog(
                nearColor: weather.fogNearColor,
                farColor: weather.fogFarColor,
                distances: SIMD4(
                    weather.fogNearDistance, weather.fogFarDistance,
                    weather.fogPower, weather.fogMaximum
                ),
                enabled: 1
            )
        }
        if let fog = interior {
            return FrameFog(
                nearColor: fog.nearColor,
                farColor: fog.farColor,
                distances: SIMD4(fog.nearDistance, fog.farDistance, fog.power, fog.maximum),
                enabled: 1
            )
        }
        return FrameFog(nearColor: .zero, farColor: .zero, distances: SIMD4(0, 1, 1, 0), enabled: 0)
    }

    /// 0 without a weather sky, 2 when the sky objects draw too, else 1.
    func weatherSkyMode(_ light: FrameLight) -> UInt32 {
        light.weatherSky == nil ? 0 : skyCelestial != nil && frameCelestial != nil ? 2 : 1
    }

    /// The game drops the scene scale from grass when the fog has no distance at all.
    func grassOutputScale(fog: FrameFog) -> Float {
        fog.distances.x == 0 && fog.distances.y == 0 ? 1 : EyeAdaptation.sceneScale
    }
}
