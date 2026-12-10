// The `SPGD` records the weather change draws, with their densities.
// See docs/rendering/precipitation.md, section "Weather changes".

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyRenderCore

nonisolated extension WeatherSystem {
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
