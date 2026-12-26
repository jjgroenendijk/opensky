// A tangent-space normal map tilts the normal along +u and +v of the texture
// (docs/opensky/rendering/surface-shading.md).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct NormalMapRenderTests {
    /// The front of the box has +u to the right (+x) and +v down (-z). A texel that tilts the
    /// normal by 45 degrees along one of them faces a sun that stands there.
    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: [
            (texel: SIMD3<Float>(1, 0, 1), towards: SIMD3<Float>(1, 0, 0)),
            (SIMD3(-1, 0, 1), SIMD3(-1, 0, 0)),
            (SIMD3(0, 1, 1), SIMD3(0, 0, -1)),
            (SIMD3(0, -1, 1), SIMD3(0, 0, 1))
        ]
    )
    func aTexelTiltsTheNormalAlongTheTexture(
        texel: SIMD3<Float>, towards: SIMD3<Float>
    ) throws {
        func pixel(toSun: SIMD3<Float>) throws -> SIMD3<Int> {
            try SurfaceProbe.pixel(
                SurfaceProbe.material(normalTexture: "normal"),
                maps: [
                    "diffuse": SIMD3(repeating: 0.8), "normal": simd_normalize(texel) * 0.5 + 0.5
                ],
                light: .init(ambient: 0, toSun: toSun, sun: SIMD3(repeating: 0.8))
            )
        }
        let front = SIMD3<Float>(0, -1, 0)
        let facing = try pixel(toSun: simd_normalize(front + towards))
        let away = try pixel(toSun: simd_normalize(front - towards))
        #expect(facing.x > 100, "\(facing)")
        #expect(away.x < 10, "\(away)")
    }

    /// The view along -y shifts v by 0.04 times the sign of the height
    /// (docs/skyrim/rendering/surface-shading.md#parallax). The texture is white above
    /// the middle, where the pixel lies.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func plainParallaxTakesTheViewInTheSpaceOfTheModel() throws {
        func pixel(height: Float) throws -> SIMD3<Int> {
            var shading = SurfaceShading()
            shading.terms = [.parallax]
            shading.detailTexture = "height"
            return try SurfaceProbe.pixel(
                SurfaceProbe.material(shading: shading, diffuseTexture: "topOnly"),
                maps: ["topOnly": .one, "height": SIMD3(repeating: height)]
            )
        }
        let (raised, sunk) = try (pixel(height: 1), pixel(height: 0))
        #expect(raised.x > 100, "\(raised)")
        #expect(sunk.x < 10, "\(sunk)")
    }
}
