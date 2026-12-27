// The wind of the current weather. See docs/skyrim/sky/weather.md#wind.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyRenderCore

nonisolated extension WeatherSystem {
    /// The wind of the current weather at its drawn angle. Calm when no weather is active.
    public var currentWind: WindState {
        resolvedWeather?.wind.turned(byShare: windTurn) ?? .calm
    }

    /// The speed of `currentWind`, 0 to 1.
    public var windSpeed: Float {
        currentWind.speed
    }

    /// Draws the wind's place in its range: of four even draws, the one nearest the middle.
    func drawWindTurn() {
        var random = SplitMix64(seed: UInt64(toWeather?.rawValue ?? 0) << 32 ^ epoch)
        let draws = (0 ..< 4).map { _ in random.unitFloat() * 2 - 1 }
        windTurn = draws.min { abs($0) < abs($1) } ?? 0
    }
}
