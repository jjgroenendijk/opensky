// Plays the weather's sounds at their mix volume and its thunder strikes. Weather sounds
// have no position (docs/skyrim/sky/weather-events.md#weather-sounds).

import OpenSkyAudio
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWeather

extension WorldAudioSoundDirector {
    /// A volume change below this is not sent again.
    static let weatherVolumeStep: Float = 0.01

    /// Starts, sets, and stops the weather loops to match `levels` (thunder excluded).
    func updateWeatherLoops(_ levels: [WeatherSoundLevel]) {
        guard engine.isRunning else { return }
        let live = Set(engine.sources.map(\.id))
        weatherThunder = weatherThunder.filter { $0.value < 0 || live.contains($0.value) }
        let wanted = Dictionary(
            levels.filter { !$0.isThunder }.map { ($0.sound, $0.volume) },
            uniquingKeysWith: max
        )
        for (sound, loop) in weatherLoops where wanted[sound] == nil {
            if let source = loop.source {
                _ = engine.stopSource(id: source)
            }
            weatherLoops[sound] = nil
        }
        for (sound, volume) in wanted {
            if let loop = weatherLoops[sound] {
                guard let source = loop.source, live.contains(source) else {
                    if loop.source != nil {
                        weatherLoops[sound] = nil
                    }
                    continue
                }
                if abs(loop.volume - volume) > Self.weatherVolumeStep {
                    _ = engine.fadeSource(id: source, to: volume, overSeconds: 0)
                    weatherLoops[sound] = (source, volume)
                }
                continue
            }
            weatherLoops[sound] = (nil, volume)
            playback.playResolved(id: sound, at: nil, kind: "weather", loops: true) { [weak self] in
                guard let self, let loop = weatherLoops[sound], loop.source == nil else {
                    return false
                }
                weatherLoops[sound] = ($0, loop.volume)
                _ = engine.fadeSource(id: $0, to: loop.volume, overSeconds: 0)
                return true
            } failed: { [weak self] in
                self?.weatherLoops[sound] = nil
            }
        }
    }

    /// The thunder entries whose sound still plays; they do not roll.
    var playingThunder: Set<FormID> {
        Set(weatherThunder.keys)
    }

    func playThunder(_ strike: WeatherSoundLevel) {
        weatherThunder[strike.sound] = -1
        playback.playResolved(id: strike.sound, at: nil, kind: "thunder") { [weak self] in
            guard let self else { return false }
            weatherThunder[strike.sound] = $0
            _ = engine.fadeSource(id: $0, to: strike.volume, overSeconds: 0)
            return true
        } failed: { [weak self] in
            self?.weatherThunder[strike.sound] = nil
        }
    }

    /// Stops every weather sound, for a sky mode change or no weather.
    func stopWeatherSounds() {
        for source in weatherLoops.values.compactMap(\.source) + weatherThunder.values
            where source >= 0
        {
            _ = engine.stopSource(id: source)
        }
        weatherLoops = [:]
        weatherThunder = [:]
    }
}
