// The maps that scale the light sum keep their stored values
// (docs/skyrim/rendering/surface-shading.md#the-games-lit-surface).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct LightMapRenderTests {
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aGlowMapScalesTheEmissiveColourByItsStoredValue() throws {
        let diffuse = ["diffuse": SIMD3<Float>(repeating: 0.8)]
        var plain = SurfaceShading()
        plain.terms = [.emissive]
        plain.emissiveColor = SIMD3(repeating: 0.8 * 102 / 255)
        plain.emissiveMultiple = 1
        let expected = try SurfaceProbe.pixel(
            SurfaceProbe.material(shading: plain), maps: diffuse, light: .init(ambient: 0)
        )
        var glowing = plain
        glowing.terms = [.emissive, .glowMap]
        glowing.emissiveColor = SIMD3(repeating: 0.8)
        glowing.glowTexture = "glow"
        let shown = try SurfaceProbe.pixel(
            SurfaceProbe.material(shading: glowing),
            maps: diffuse.merging(["glow": SIMD3(repeating: 102.0 / 255)]) { map, _ in map },
            light: .init(ambient: 0)
        )
        #expect(expected.y > 30, "the box is too dark to compare: \(expected)")
        #expect(SurfaceProbe.difference(shown, expected) <= 1, "\(shown), expected \(expected)")
    }
}
