// docs/skyrim/sky/weather-events.md: the weather sound mix, the thunder roll, the lightning flash,
// and when a weather's visual effect shows.

@testable import OpenSkyFormatsESM
import OpenSkyWeather
import simd
import Testing

struct WeatherAudioTests {
    private static let rain = FormID(0x10)
    private static let wind = FormID(0x11)
    private static let thunder = FormID(0x12)

    private static func data(
        precipitationBegin: Float = 0, precipitationEnd: Float = 0, thunderFrequency: UInt8 = 1
    ) -> Weather.WeatherData {
        Weather.WeatherData(
            windSpeed: 0, transDelta: 0, sunGlare: 0, sunDamage: 0,
            precipitationBeginFadeIn: precipitationBegin, precipitationEndFadeOut: precipitationEnd,
            thunderBeginFadeIn: 0, thunderEndFadeOut: 0, thunderFrequency: thunderFrequency,
            flags: 0, lightningColor: SIMD3(0.5, 0.5, 0.5), windDirection: 0,
            windDirectionRange: 0
        )
    }

    /// Rain with byte 6 = 128 is at (0.75 - b) / (1 - b) halfway through a 0.75 fade.
    @Test func rainFadesInPastItsBegin() throws {
        let side = WeatherSoundSide(
            sounds: [WeatherSound(sound: Self.rain, type: 1)],
            data: Self.data(precipitationBegin: 128 / 255)
        )
        let early = WeatherSoundMix.levels(new: side, old: nil, progress: 0.4)
        #expect(early.first?.volume == 0)
        let level = try #require(WeatherSoundMix.levels(new: side, old: nil, progress: 0.75).first)
        let begin: Float = 128 / 255.25
        #expect(abs(level.volume - (0.75 - begin) / (1 - begin)) < 1e-5)
    }

    @Test func windFollowsTheProgressAndTheLouderShareWins() {
        let new = WeatherSoundSide(sounds: [WeatherSound(sound: Self.wind, type: 2)], data: nil)
        let old = new
        let levels = WeatherSoundMix.levels(new: new, old: old, progress: 0.3)
        #expect(levels.count == 1)
        #expect(abs(levels[0].volume - 0.7) < 1e-5)
    }

    @Test func precipitationOffDropsTheRain() {
        let side = WeatherSoundSide(sounds: [WeatherSound(sound: Self.rain, type: 1)], data: nil)
        #expect(WeatherSoundMix.levels(
            new: side, old: nil, progress: 1, precipitationOn: false
        ).isEmpty)
    }

    /// With frequency 1 and one entry every roll hits, but a playing entry never rolls.
    @Test func thunderStrikesOnlyWhileQuiet() {
        let level = WeatherSoundLevel(
            sound: Self.thunder, isThunder: true, volume: 1, thunderFrequency: 1
        )
        var roller = ThunderRoller(seed: 1)
        #expect(roller.advance(seconds: 0.03, levels: [level], playing: []).count == 1)
        #expect(roller.advance(seconds: 0.03, levels: [level], playing: [Self.thunder]).isEmpty)
    }

    @Test func aZeroFrequencyNeverStrikes() {
        let level = WeatherSoundLevel(
            sound: Self.thunder, isThunder: true, volume: 1, thunderFrequency: 0
        )
        var roller = ThunderRoller(seed: 1)
        #expect(roller.advance(seconds: 1, levels: [level], playing: []).isEmpty)
    }

    /// The flash starts at 1, falls straight to 0 over 0.25 s, and caps at the lightning colour.
    @Test func theFlashFadesAndIsCapped() {
        var flash = LightningFlash()
        flash.strike()
        #expect(flash.strength == 1)
        flash.advance(seconds: 0.125)
        #expect(abs(flash.strength - 0.5) < 1e-5)
        let lit = flash.lit(SIMD3(0.6, 0.1, 0), factor: 1, cap: SIMD3(repeating: 0.5))
        #expect(lit == SIMD3(0.5, 0.5, 0.5))
        let ambient = flash.lit(SIMD3(0, 0, 0), factor: 0.3, cap: SIMD3(repeating: 1))
        #expect(abs(ambient.x - 0.15) < 1e-5)
        flash.advance(seconds: 1)
        #expect(flash.strength == 0)
        #expect(flash.lit(SIMD3(0.9, 0, 0), factor: 1, cap: .zero) == SIMD3(0.9, 0, 0))
    }

    @Test func theVisualEffectsFollowTheirShares() {
        let new = (effect: Optional(FormID(0x20)), begin: Float(0.5))
        let old = (effect: Optional(FormID(0x21)), end: Float(0.25))
        #expect(WeatherEffectPlan.wanted(new: new, old: old, progress: 0.1, fullSky: true)
            == [FormID(0x21)])
        #expect(WeatherEffectPlan.wanted(new: new, old: old, progress: 0.6, fullSky: true)
            == [FormID(0x20)])
        #expect(WeatherEffectPlan.wanted(new: new, old: old, progress: 0.6, fullSky: false)
            .isEmpty)
    }
}
