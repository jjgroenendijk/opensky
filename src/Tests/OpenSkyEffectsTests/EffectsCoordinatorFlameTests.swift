// The flames that show, as effect models (docs/skyrim/magic/flame-spells.md#the-model).

@testable import OpenSkyEffects
import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct EffectsCoordinatorFlameTests {
    private static func flame(_ number: Int) -> LiveFlame {
        var place = matrix_identity_float4x4
        place.columns.3 = SIMD4(1, 2, Float(number), 1)
        return LiveFlame(
            number: number, model: "flame.nif", transform: place, light: nil, lengthShare: 0.5
        )
    }

    @Test func eachFlameIsAModelThatMayFeedItsAddOns() {
        let effects = EffectsCoordinator()
        let flames = [Self.flame(1), Self.flame(2)]
        effects.showFlames(flames)
        let models = effects.flameModels
        #expect(models.map(\.path) == ["flame.nif", "flame.nif"])
        #expect(models.map(\.instanceID) == flames.map(\.instanceID))
        #expect(models.map(\.transform) == flames.map(\.transform))
        #expect(models.allSatisfy { $0.addOns == .whenFlagged })
        effects.showFlames([])
        #expect(effects.flameModels.isEmpty)
    }

    @Test func withoutMeshesNoModelNamesAVariation() {
        #expect(EffectsCoordinator().widestDeclinationVariation(ofModel: "flame.nif") == nil)
    }
}
