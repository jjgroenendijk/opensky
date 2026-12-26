// The highlight and the reflection of an object fade with its distance, on both culling paths
// (docs/skyrim/rendering/object-fade.md#highlight-and-reflection).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct HighlightFadeRenderTests {
    nonisolated private static let places: [(units: Float, share: Float)] = [
        (3880, 1), (4104, 0.5), (4330, 0)
    ]

    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: places, [false, true]
    )
    func theHighlightFades(place: (units: Float, share: Float), gpuCulling: Bool) throws {
        var shading = SurfaceShading()
        shading.terms = [.specular]
        func pixel(strength: Float, distance: SurfaceProbe.Distance?) throws -> SIMD3<Int> {
            try SurfaceProbe.pixel(
                SurfaceProbe.material(
                    shading: shading, specular: SIMD3(repeating: strength), glossiness: 10
                ),
                maps: ["diffuse": .zero],
                light: .init(
                    ambient: 0, toSun: SIMD3(0, -1, 0), sun: .one, normal: SIMD3(0, -1, 0)
                ),
                distance: distance
            )
        }
        let shown = try pixel(
            strength: 0.8, distance: .init(units: place.units, gpuCulling: gpuCulling)
        )
        let expected = try pixel(strength: 0.8 * place.share, distance: nil)
        #expect(SurfaceProbe.difference(shown, expected) <= 1, "\(shown), expected \(expected)")
    }

    /// An eye without the environment flag keeps its reflection.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device), arguments: [false, true])
    func theReflectionFadesOnlyWithItsTerm(gpuCulling: Bool) throws {
        func pixel(_ terms: SurfaceShading.Terms, units: Float) throws -> SIMD3<Int> {
            var shading = SurfaceShading()
            shading.terms = terms
            shading.environmentTexture = "cube"
            return try SurfaceProbe.pixel(
                SurfaceProbe.material(shading: shading),
                maps: ["diffuse": .zero, "cube": SIMD3(repeating: 0.8)],
                light: .init(ambient: 0),
                distance: .init(units: units, gpuCulling: gpuCulling)
            )
        }
        let near = try pixel([.environment, .environmentDistanceFade], units: 3880)
        #expect(near.x > 50)
        #expect(try pixel([.environment, .environmentDistanceFade], units: 4330) == .zero)
        #expect(try pixel([.environment], units: 4330) == near)
    }
}
