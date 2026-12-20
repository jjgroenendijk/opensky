// The `SPGD` records the weather change draws, with their densities.
// See docs/skyrim/sky/precipitation.md, section "Weather changes".

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyRenderCore
import simd

nonisolated extension WeatherSystem {
    /// How strong the water activators' rain ripples show: the rain transition past a
    /// point 0.2 after the weather's fade-in begin
    /// (docs/skyrim/rendering/water.md#rain-and-wading).
    public var rainRippleStrength: Float {
        guard
            let id = currentWeatherID, let weather = store.weather(id),
            weather.data?.precipitation == .rainy
        else { return 0 }
        return Self.rainRippleStrength(
            transition: outgoingWeatherID == nil ? 1 : transitionFraction,
            beginFadeIn: weather.data?.precipitationBeginFadeIn ?? 0
        )
    }

    /// `clamp((t - (a + 0.2)) / (1 - (a + 0.2)), 0, 1)`; a start past the end shows none.
    public static func rainRippleStrength(transition: Float, beginFadeIn: Float) -> Float {
        let start = beginFadeIn + 0.2
        guard transition.isFinite, start.isFinite, start < 1 else { return 0 }
        return simd_clamp((transition - start) / (1 - start), 0, 1)
    }

    /// The new weather's record fades in after its fade-in begin, and the old weather's
    /// fades out by its fade-out end. A settled weather draws its record whole.
    public func precipitationDraws(
        in records: EffectRecordStore,
        plugin: String
    ) -> [PrecipitationDraw] {
        func particles(_ id: FormID?) -> (PrecipitationParticles, Weather.WeatherData?)? {
            guard
                let id, let weather = store.weather(id),
                let link = weather.sky.precipitation,
                let record = records.shaderParticles.resolve(link, fromPlugin: plugin)?.record,
                let particles = PrecipitationParticles(record: record)
            else { return nil }
            return (particles, weather.data)
        }
        let new = particles(currentWeatherID)
        let old = particles(outgoingWeatherID)
        return PrecipitationDraw.crossFade(
            from: old.map { ($0.0, $0.1?.precipitationEndFadeOut ?? 1) },
            to: new.map { ($0.0, $0.1?.precipitationBeginFadeIn ?? 0) },
            progress: outgoingWeatherID == nil ? 1 : transitionFraction
        )
    }
}
