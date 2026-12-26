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
}
