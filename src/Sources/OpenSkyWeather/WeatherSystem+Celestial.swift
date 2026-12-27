// The sun, moons, stars, and aurora of the current climate and weather blend.

import OpenSkyGameData
public import OpenSkyRenderCore

nonisolated extension WeatherSystem {
    public func celestialSky(
        hour: Float,
        daysPassed: Float,
        settings: SkySettings,
        moonTracks: MoonTracks? = nil
    ) -> CelestialSky {
        CelestialSky.resolve(
            at: (hour, daysPassed),
            climate: climate,
            weathers: blendedWeathers.compactMap { entry in
                store.weather(entry.weather).map { ($0, entry.weight) }
            },
            settings: settings,
            moonTracks: moonTracks
        )
    }

    /// Whether the sun-gaze test's hours hold: the climate's sunrise begin to sunset end.
    public func isSunHours(hour: Float) -> Bool {
        TimeOfDayWeights.isSunHours(hour, timing: climateTiming())
    }
}
