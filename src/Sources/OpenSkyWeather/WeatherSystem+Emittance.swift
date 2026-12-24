// The `Effect Lighting` colour a region's weather gives to references whose `XEMI`
// names the region (docs/skyrim/formats/nif-materials.md#effect-shapes).

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRenderCore
import simd

nonisolated extension WeatherSystem {
    /// Each region's `Effect Lighting` colour at `hour`. A region without a weather or
    /// colour is left out, so its references fall back to the scene light.
    public func regionEmittance(for regions: Set<UInt32>, hour: Float) -> [UInt32: SIMD3<Float>] {
        guard !regions.isEmpty else { return [:] }
        let weights = timeOfDayWeights(hour: hour)
        var colours: [UInt32: SIMD3<Float>] = [:]
        for id in regions {
            if id == RegionEmittance.skyStaticsKey {
                colours[id] = skyStaticsColour(weights: weights)
                continue
            }
            guard
                let region = store.region(FormID(id)),
                let weather = Self.emittanceWeather(of: region, active: currentWeatherID),
                let layer = store.weather(weather)?.colors(for: .effectLighting)
            else { continue }
            colours[id] = weights.blend(layer.sunrise, layer.day, layer.sunset, layer.night)
        }
        return colours
    }

    /// The sky statics colour (`NAM0` component 13) at the time of day, blended over the
    /// transition as the sky is.
    func skyStaticsColour(weights: TimeOfDayWeights) -> SIMD3<Float>? {
        var colour = SIMD3<Float>.zero
        var found = false
        for (id, weight) in blendedWeathers {
            guard let layer = store.weather(id)?.colors(for: .skyStatics) else { continue }
            colour += weight * weights.blend(layer.sunrise, layer.day, layer.sunset, layer.night)
            found = true
        }
        return found ? colour : nil
    }

    /// How far each sky static shows: `(1 - t) × old + t × new` at transition fraction `t`,
    /// where a weather counts 1 when its `TNAM` lists the base
    /// (docs/skyrim/sky/weather-events.md#sky-statics).
    public func skyStaticFade(of base: FormID) -> Float {
        let listed = { (id: FormID?) -> Float in
            id.flatMap { self.store.weather($0) }?.sky.skyStatics.contains(base) == true ? 1 : 0
        }
        let (old, new) = (listed(outgoingWeatherID), listed(currentWeatherID))
        let share = transitionFraction
        return old == new ? new : (1 - share) * old + share * new
    }

    /// The transition fraction a region light is scaled by: 1 when no weather fades out.
    public var emittanceTransition: Float {
        outgoingWeatherID == nil ? 1 : transitionFraction
    }

    /// The game keeps a weather per region; OpenSky runs one. So a region takes the
    /// active weather when it lists it, else its most likely weather.
    static func emittanceWeather(of region: Region, active: FormID?) -> FormID? {
        if let active, region.weatherList.contains(where: { $0.weather == active }) {
            return active
        }
        return region.weatherList.max { $0.chance < $1.chance }?.weather
    }
}
