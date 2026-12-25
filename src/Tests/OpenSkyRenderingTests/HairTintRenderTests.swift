// The green vertex colour says how far hair takes the hair colour
// (docs/skyrim/rendering/surface-shading.md#faces-skin-and-hair).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct HairTintRenderTests {
    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: [(green: Float(0.5), factor: Float(0.7)), (0, 1), (1, 0.4)]
    )
    func hairTakesItsColourByTheGreenVertexColour(green: Float, factor: Float) throws {
        var shading = SurfaceShading()
        shading.tintColor = SIMD3(repeating: 0.4)
        let shown = try SurfaceProbe.pixel(
            SurfaceProbe.material(shading: shading, tintsHair: true),
            maps: ["diffuse": SIMD3(repeating: 0.8)], vertexColour: SIMD3(0.2, green, 0.9)
        )
        let expected = try SurfaceProbe.pixel(
            SurfaceProbe.material(), maps: ["diffuse": SIMD3(repeating: 0.8)],
            vertexColour: SIMD3(repeating: factor)
        )
        #expect(SurfaceProbe.difference(shown, expected) <= 1, "\(shown), expected \(expected)")
    }
}
