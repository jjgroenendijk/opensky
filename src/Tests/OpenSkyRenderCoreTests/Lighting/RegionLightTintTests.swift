// A placed light whose `XEMI` names a region (docs/skyrim/world/distant-lod.md#window-glow).

import OpenSkyRenderCore
import simd
import Testing

struct RegionLightTintTests {
    private static func light(region: UInt32?) -> RenderPointLight {
        var light = RenderPointLight(
            position: .zero, radius: 100, color: SIMD3(1, 0.5, 0.25), falloffExponent: 1
        )
        light.emittanceRegion = region
        return light
    }

    @Test func regionColourCappedAndScaledByTransition() {
        let tint = Self.light(region: 7).regionTint(RegionEmittance(
            colours: [7: SIMD3(0.95, 1.4, 0.21)],
            transition: 0.5
        ))
        #expect(tint == SIMD3(0.475, 0.5, 0.105))
    }

    @Test func lightWithoutRegionColourKeepsItsColour() {
        #expect(Self.light(region: 7)
            .regionTint(RegionEmittance(transition: 0.5)) == SIMD3(repeating: 1))
        #expect(Self.light(region: nil)
            .regionTint(RegionEmittance(colours: [7: .zero])) == SIMD3(repeating: 1))
    }
}
