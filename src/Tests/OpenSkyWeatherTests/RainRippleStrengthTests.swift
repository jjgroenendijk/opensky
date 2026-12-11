import OpenSkyWeather
import Testing

/// docs/rendering/water.md#rain-and-wading: the rain ripples start 0.2 after the fade-in
/// begin and are whole at the end of the change.
struct RainRippleStrengthTests {
    @Test func theRipplesStartPastTheFadeInBegin() {
        #expect(WeatherSystem.rainRippleStrength(transition: 0.3, beginFadeIn: 0.1) == 0)
        let half = WeatherSystem.rainRippleStrength(transition: 0.65, beginFadeIn: 0.1)
        #expect(abs(half - 0.5) < 1e-5)
        #expect(WeatherSystem.rainRippleStrength(transition: 1, beginFadeIn: 0.1) == 1)
    }

    @Test func aStartPastTheEndShowsNone() {
        #expect(WeatherSystem.rainRippleStrength(transition: 1, beginFadeIn: 0.9) == 0)
    }
}
