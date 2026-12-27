// A weather's visual effect plays its art at the camera
// (docs/skyrim/sky/weather-events.md#weather-visual-effect).

@testable import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyRendering
import OpenSkyWorldInterface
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

    /// The graph takes `StopEffect`, so the art stays; a new start plays beside it.
    @Test func aGraphThatTakesTheStopEventKeepsTheArt() throws {
        let effects = try EffectsCoordinator(records: EffectCatalogTests.records())
        let poser = StoppingEffectPoser()
        effects.posing = poser
        effects.showWeatherEffect(FormID(0x801), shown: true)
        let id = try #require(effects.visualEffects.instances.first?.id)
        #expect(effects.showWeatherEffect(FormID(0x801), shown: false))
        #expect(poser.raised == ["StopEffect \(id)"])
        #expect(!effects.showWeatherEffect(FormID(0x801), shown: false))
        effects.stepWeatherStops(3)
        #expect(effects.visualEffects.instances.map(\.id) == [id])
        effects.showWeatherEffect(FormID(0x801), shown: true)
        #expect(effects.visualEffects.instances.count == 2)
        effects.stepWeatherStops(0.1)
        #expect(!effects.visualEffects.instances.map(\.id).contains(id))
        #expect(effects.visualEffects.instances.count == 1)
        #expect(effects.weatherStops.isEmpty)
    }

    @Test func aLoadRemovesTheArtAtOnce() throws {
        let effects = try EffectsCoordinator(records: EffectCatalogTests.records())
        let poser = StoppingEffectPoser()
        effects.posing = poser
        effects.showWeatherEffect(FormID(0x801), shown: true)
        effects.showWeatherEffect(FormID(0x801), shown: false)
        effects.showWeatherEffect(FormID(0x801), shown: true)
        effects.removeWeatherEffects()
        #expect(effects.visualEffects.instances.isEmpty)
        #expect(effects.weatherStops.isEmpty)
        #expect(poser.raised.count == 1)
    }

    /// An ending effect that something else removed leaves no stop behind.
    @Test func aStopWithoutItsArtIsForgotten() throws {
        let effects = try EffectsCoordinator(records: EffectCatalogTests.records())
        let poser = StoppingEffectPoser()
        effects.posing = poser
        effects.showWeatherEffect(FormID(0x801), shown: true)
        effects.showWeatherEffect(FormID(0x801), shown: false)
        effects.removeAll()
        effects.stepWeatherStops(0.1)
        #expect(effects.weatherStops.isEmpty)
        #expect(poser.pose([], deltaTime: 0).isEmpty)
        #expect(poser.playedSequences(ofEffect: 1).isEmpty)
    }

    @Test func aMissingFormShowsNothing() throws {
        let effects = try EffectsCoordinator(records: EffectCatalogTests.records())
        #expect(!effects.showWeatherEffect(FormID(0x999), shown: true))
        #expect(effects.visualEffects.instances.isEmpty)
    }
}

/// A poser whose graphs take every event.
private final class StoppingEffectPoser: EffectModelPosing {
    private(set) var raised: [String] = []

    func pose(_: [VisualEffectModel], deltaTime _: Float) -> [Int: PosedEffectModel] {
        [:]
    }

    func playedSequences(ofEffect _: Int) -> [PlayedSequence] {
        []
    }

    func explosionModelState(_: String) -> ExplosionModelState {
        .loading
    }

    func graphStatus(ofEffect _: Int, model _: String) -> EffectGraphStatus {
        .running(ended: false)
    }

    func raise(_ event: String, onEffect id: Int) -> Bool {
        raised.append("\(event) \(id)")
        return true
    }
}
