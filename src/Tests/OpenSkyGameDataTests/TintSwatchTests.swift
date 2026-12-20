// An NPC tint layer whose `TIAS` names a race preset takes that preset's colour
// (docs/skyrim/formats/actors.md#tint-swatches).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import Testing

struct TintSwatchTests {
    private static let base = FormID(0x7)
    private static let swatch = FormID(0x900)
    private static let gold = SIMD4<UInt8>(200, 160, 40, 0)
    private static let own = SIMD4<UInt8>(10, 20, 30, 0)

    private static let masks = [
        RaceTintMask(index: 1, presets: [
            RaceTintPreset(color: FormID(0x901), index: 45),
            RaceTintPreset(color: swatch, index: 46),
            RaceTintPreset(color: nil, index: 47)
        ])
    ]

    private static func appearance(_ layers: [ActorTintLayer]) -> ResolvedActorAppearance {
        var appearance = ResolvedActorAppearanceFixture.bare(base: base)
        appearance.tintLayers = layers
        return appearance
    }

    private static func colours(presets: [Int16?]) -> [SIMD4<UInt8>?] {
        let layers = presets.map {
            ActorTintLayer(index: 1, color: own, interpolation: 40, preset: $0)
        }
        return appearance(layers).applyingTintSwatches(masks: masks) {
            $0 == swatch ? gold : nil
        }.tintLayers.map(\.color)
    }

    @Test func aMatchingPresetGivesItsColour() {
        #expect(Self.colours(presets: [46]) == [Self.gold])
    }

    @Test func noMatchOrNoPresetKeepsTheLayerColour() {
        #expect(Self.colours(presets: [-1, nil, 99, 47, 45]) == Array(
            repeating: Self.own,
            count: 5
        ))
    }

    @Test func theStrengthStays() {
        let layer = ActorTintLayer(index: 1, color: Self.own, interpolation: 40, preset: 46)
        let swatched = Self.appearance([layer]).applyingTintSwatches(masks: Self.masks) { _ in
            Self.gold
        }
        #expect(swatched.tintLayers.first?.interpolation == 40)
    }
}
