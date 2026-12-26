// The green vertex colour says how far hair takes the hair colour, in its base colour
// and in one lobe of its highlight (docs/skyrim/rendering/surface-shading.md#faces-skin-and-hair).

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

    /// The documented example of the highlight, on a black hair texture.
    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: [
            (SIMD3<Float>(0, -0.55, 0.83516), SIMD3<Float>(0.616, 0.612, 0.504)),
            (SIMD3<Float>(0, -0.6, 0.8), SIMD3<Float>(0.0970, 0.0976, 0.0866))
        ]
    )
    func hairTakesTheTwoLobeHighlight(normal: SIMD3<Float>, highlight: SIMD3<Float>) throws {
        var hair = SurfaceShading()
        hair.terms = [.specular, .anisotropicLighting]
        hair.tintColor = SIMD3(0.635, 0.604, 0.447)
        let shown = try SurfaceProbe.pixel(
            SurfaceProbe.material(
                shading: hair, tintsHair: true,
                specular: SIMD3(0.875, 0.941, 0.957) * 0.5 * 1.82, glossiness: 70
            ),
            maps: ["diffuse": .zero],
            light: .init(
                ambient: 0, toSun: SIMD3(0.48, -0.36, 0.8), sun: SIMD3(1, 0.95, 0.9), normal: normal
            )
        )
        var glowing = SurfaceShading()
        glowing.terms = [.emissive]
        glowing.emissiveColor = highlight
        glowing.emissiveMultiple = 1
        let expected = try SurfaceProbe.pixel(
            SurfaceProbe.material(shading: glowing), maps: ["diffuse": .one],
            light: .init(ambient: 0)
        )
        #expect(SurfaceProbe.difference(shown, expected) <= 4, "\(shown), expected \(expected)")
    }
}
