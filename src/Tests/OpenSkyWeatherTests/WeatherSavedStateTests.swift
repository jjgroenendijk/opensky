// The weather state the world map saves and puts back, over synthetic fixtures.

@testable import OpenSkyFormatsESM
@testable import OpenSkyWeather
import OpenSkyWorldInterface
import Testing

struct WeatherSavedStateTests {
    /// A running transition comes back where it was, and so does a script's override.
    @Test func aRestoredStateResumesItsTransition() throws {
        let system = try WeatherSystem(store: WeatherRuntimeTests.store(), worldspaceFormID: 0x500)
        system.forceWeather(FormID(0x100), transition: .instant)
        system.forceWeather(FormID(0x200), transition: .timed)
        system.update(hour: 12, elapsedGameHours: 0.001)
        let progress = system.transitionFraction
        let saved = system.savedState()

        system.forceWeather(FormID(0x100), transition: .instant)
        system.update(hour: 12)
        #expect(system.currentWeatherID == FormID(0x100))
        #expect(system.transitionFraction == 1)

        system.restore(saved)
        system.update(hour: 12)
        #expect(system.savedState() == saved)
        #expect(system.currentWeatherID == FormID(0x200))
        #expect(system.outgoingWeatherID == FormID(0x100))
        #expect(system.transitionFraction == progress)
        #expect(system.forced == FormID(0x200))
    }
}
