// The sky of the world map: the World Map Weather at once, the full sky mode, and no sun,
// with the weather state put back when the map camera ends
// (docs/skyrim/ui/world-map.md#world-map).

import OpenSkyGameData
import OpenSkyWeather
import OpenSkyWorldInterface

extension GameSession {
    public var showsWorldMapSky: Bool {
        get { sky.worldMap != nil }
        set {
            guard newValue != showsWorldMapSky else { return }
            if newValue { enterWorldMapSky() } else { leaveWorldMapSky() }
        }
    }

    private func enterWorldMapSky() {
        let saved = weather?.savedState()
        if
            let weather, let mapWeather = weather.store.worldMapWeather,
            weather.store.weather(mapWeather) != nil
        {
            weather.forceWeather(mapWeather, transition: .instant)
        }
        sky.worldMap = WorldMapSky(savedWeather: saved)
    }

    private func leaveWorldMapSky() {
        if let saved = sky.worldMap?.savedWeather {
            weather?.restore(saved)
        }
        sky.worldMap = nil
    }
}
