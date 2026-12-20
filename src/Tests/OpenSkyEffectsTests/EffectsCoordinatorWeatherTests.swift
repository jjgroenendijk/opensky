// A weather's visual effect plays its art at the camera
// (docs/skyrim/sky/weather-events.md#weather-visual-effect).

@testable import OpenSkyEffects
import OpenSkyFormatsESM
@testable import OpenSkyRendering
import Testing

@MainActor
struct EffectsCoordinatorWeatherTests {
    @Test func theWeatherEffectPlaysAtTheCameraUntilHidden() throws {
        let effects = try EffectsCoordinator(records: EffectCatalogTests.records())
        #expect(effects.showWeatherEffect(FormID(0x801), shown: true))
        let instance = try #require(effects.visualEffects.instances.first)
        #expect(instance.cause == .weather)
        #expect(instance.spec.attachesToCamera)
        #expect(instance.spec.membrane == nil)
        #expect(effects.showWeatherEffect(FormID(0x801), shown: false))
        #expect(effects.visualEffects.instances.isEmpty)
    }

    @Test func aMissingFormShowsNothing() throws {
        let effects = try EffectsCoordinator(records: EffectCatalogTests.records())
        #expect(!effects.showWeatherEffect(FormID(0x999), shown: true))
        #expect(effects.visualEffects.instances.isEmpty)
    }
}
