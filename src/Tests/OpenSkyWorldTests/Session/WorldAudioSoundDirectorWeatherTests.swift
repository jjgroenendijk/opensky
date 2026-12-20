// The weather's sounds over the director: one loop per mixed sound, thunder that rolls
// only while quiet, and a stop for a sky mode change (docs/skyrim/sky/weather-events.md).

@testable import OpenSkyAudio
@testable import OpenSkyFormatsESM
@testable import OpenSkyWeather
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import Testing

@MainActor
struct WorldAudioSoundDirectorWeatherTests {
    private typealias Fixture = WorldAudioDirectorFixture
    private static let rain = FormID(0xAAA)

    private func director(engine: WorldAudioEngine) -> WorldAudioSoundDirector {
        Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/rain.xwm"], loops: true
            )
        )
    }

    @Test func aMixedSoundLoopsUntilTheMixDropsIt() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine)
        let level = WeatherSoundLevel(sound: Self.rain, isThunder: false, volume: 0.5)
        director.updateWeatherLoops([level])
        #expect(engine.sources.count == 1)
        #expect(engine.sources.first?.loops == true)
        var louder = level
        louder.volume = 0.9
        director.updateWeatherLoops([louder])
        #expect(engine.sources.count == 1)
        #expect(director.weatherLoops[Self.rain]?.volume == 0.9)
        director.updateWeatherLoops([])
        #expect(engine.sources.isEmpty)
        #expect(director.weatherLoops.isEmpty)
    }

    @Test func aThunderStrikeCountsAsPlayingUntilTheSoundsStop() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine)
        director.playThunder(WeatherSoundLevel(sound: Self.rain, isThunder: true, volume: 1))
        #expect(director.playingThunder == [Self.rain])
        director.updateWeatherLoops([])
        #expect(director.playingThunder == [Self.rain])
        director.stopWeatherSounds()
        #expect(director.playingThunder.isEmpty)
        #expect(engine.sources.isEmpty)
    }

    @Test func theReadoutNamesEachWeatherEvent() {
        let sky = SessionSky()
        sky.weatherAudio.levels = [
            WeatherSoundLevel(sound: Self.rain, isThunder: true, volume: 0.456)
        ]
        sky.weatherAudio.strikes = 2
        sky.weatherAudio.lastStrike = Self.rain
        sky.weatherEffects = [FormID(0x950)]
        sky.skyStaticReferences = [1: FormID(0x900)]
        let readout = sky.weatherEventReadout
        #expect(readout["sounds"] == "\(Self.rain.description) thunder@0.46")
        #expect(readout["thunderStrikes"] == "2")
        #expect(readout["lastThunder"] == Self.rain.description)
        #expect(readout["visualEffects"] == FormID(0x950).description)
        #expect(readout["skyStatics"] == "1")
        #expect(readout["flash"] == "0.0")
    }
}
