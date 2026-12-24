// The weather state the world map saves and puts back, and the weather of a saved game, over
// synthetic fixtures.

@testable import OpenSkyFormatsESM
@testable import OpenSkyWeather
import OpenSkyWorldInterface
import OpenSkyWorldState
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

    private static func system() throws -> WeatherSystem {
        try WeatherSystem(store: WeatherRuntimeTests.store(), worldspaceFormID: 0x500)
    }

    private static func saved(
        _ weather: UInt32?, age: Float = 0, progress: Float = 1
    ) -> SavedWeather<FormID> {
        SavedWeather(
            weather: weather.map { FormID($0) }, age: age, progress: progress, isAccelerated: false
        )
    }

    /// A transition goes on in a fresh session, a script's faster one too.
    @Test func aLoadedGameGoesOnWithItsTransition() throws {
        let before = try Self.system()
        before.scriptForce(FormID(0x100), override: false)
        before.scriptSet(FormID(0x200), override: true, accelerate: false)
        before.update(hour: 12)
        before.update(hour: 12, elapsedGameHours: 0.01)
        before.scriptSet(FormID(0x200), override: true, accelerate: true)
        let saved = try #require(before.savedWeather())
        #expect(saved.weather == FormID(0x200) && saved.previous == FormID(0x100))
        #expect(saved.override == FormID(0x200) && saved.chosen == nil)
        #expect(saved.worldspace == FormID(0x500) && saved.isAccelerated)

        let after = try Self.system()
        after.loadWeather(saved)
        #expect(after.savedWeather() == saved)
        #expect(after.transitionSpeed == before.transitionSpeed)
        after.update(hour: 12, elapsedGameHours: 0.01)
        before.update(hour: 12, elapsedGameHours: 0.01)
        #expect(after.transitionFraction == before.transitionFraction)
    }

    /// The region of the save keeps the weather, and another one picks its own.
    @Test func onlyAnotherRegionChangesTheLoadedWeather() throws {
        for (region, keeps) in [(UInt32(0x400), true), (0x401, false)] {
            let system = try Self.system()
            var saved = Self.saved(0x100)
            saved.region = FormID(region)
            saved.worldspace = FormID(0x500)
            system.loadWeather(saved)
            system.setRegions([])
            #expect(system.currentWeatherID == FormID(0x100))
            system.setRegions([FormID(0x400)])
            #expect((system.currentWeatherID == FormID(0x100)) == keeps)
            #expect(system.loadedRegion == nil)
        }
    }

    /// The game counts a missing weather as none, and a chosen one starts by itself.
    @Test func missingFormsBecomeEmpty() throws {
        let system = try Self.system()
        var saved = Self.saved(0x999)
        saved.override = FormID(0x200)
        system.loadWeather(saved)
        #expect(system.currentWeatherID == FormID(0x200) && system.forced == FormID(0x200))
        system.loadWeather(Self.saved(nil))
        #expect(system.currentWeatherID != nil && system.forced == nil)

        saved = Self.saved(0x100, progress: 0.5)
        saved.previous = FormID(0x999)
        saved.chosen = FormID(0x200)
        system.loadWeather(saved)
        #expect(system.transitionFraction == 1 && system.outgoingWeatherID == nil)
        #expect(system.pendingBaseWeather == FormID(0x200))
        #expect(system.savedWeather()?.chosen == FormID(0x200))
    }

    @Test func aLoadEntersTheWorldspaceOfTheSave() throws {
        let system = try WeatherSystem(
            store: WeatherRuntimeTests.store(), worldspaceFormID: nil
        )
        #expect(system.currentWeatherID == nil && system.savedWeather() == nil)
        var saved = Self.saved(0x100)
        saved.worldspace = FormID(0x500)
        system.loadWeather(saved)
        #expect(system.worldspaceFormID == 0x500)
        #expect(system.currentWeatherID == FormID(0x100))
    }
}
