// One light an actor (docs/skyrim/magic/archetypes.md#light-and-enhance-weapon).

import OpenSkyFormatsESM
import OpenSkyMagicInterface
import Testing

struct MagicLightTests {
    private static let light = ReferenceKey.plugin(name: "base.esm", objectID: 0x10)

    private static func held(_ sequence: UInt64, magnitude: Float) -> MagicLight {
        MagicLight(
            light: light, anchor: .actor(.player), sequence: sequence, effect: light,
            magnitude: magnitude
        )
    }

    @Test func theHighestMagnitudeShines() {
        let lights = [Self.held(1, magnitude: 5), Self.held(2, magnitude: 9)]
        #expect(MagicLight.shining(lights).map(\.sequence) == [2])
        #expect(MagicLight.shining([lights[0]]).map(\.sequence) == [1])
    }

    @Test func theFirstWinsATieAndLandedLightsAllShine() {
        let landed = MagicLight(light: Self.light, anchor: .point(.zero), remaining: 60)
        let lights = [
            Self.held(1, magnitude: 5), landed, Self.held(2, magnitude: 5), landed
        ]
        #expect(MagicLight.shining(lights).map(\.sequence) == [1, 0, 0])
    }
}
