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

    /// The graph takes `StopEffect`, so the art stays 3 s more; a new start plays beside it.
    @Test func aGraphThatTakesTheStopEventKeepsTheArtForThreeSeconds() throws {
        let effects = try EffectsCoordinator(records: EffectCatalogTests.records())
        let poser = StoppingEffectPoser()
        effects.posing = poser
        effects.showWeatherEffect(FormID(0x801), shown: true)
        let id = try #require(effects.visualEffects.instances.first?.id)
        effects.visualEffects.advance(10)
        #expect(effects.showWeatherEffect(FormID(0x801), shown: false))
        #expect(poser.raised == ["StopEffect \(id)"])
        #expect(!effects.showWeatherEffect(FormID(0x801), shown: false))
        #expect(poser.pose([], deltaTime: 0).isEmpty)
        #expect(poser.playedSequence(ofEffect: id) == nil)
        effects.visualEffects.advance(2.9)
        #expect(effects.visualEffects.instances.map(\.id) == [id])
        effects.showWeatherEffect(FormID(0x801), shown: true)
        #expect(effects.visualEffects.instances.count == 2)
        #expect(effects.visualEffects.advance(0.2) == [id])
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

    func playedSequence(ofEffect _: Int) -> String? {
        nil
    }

    func raise(_ event: String, onEffect id: Int) -> Bool {
        raised.append("\(event) \(id)")
        return true
    }
}
