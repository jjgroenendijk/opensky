// What one shadow draw takes from its caster (docs/opensky/world/trees.md).

@testable import OpenSkyRendering
import OpenSkyShaderTypes
import simd
import Testing

@MainActor
struct ShadowCasterTests {
    /// The shadow draw turns the bones with the scene pass's values and the tree clock.
    @Test func aSkinnedTreesShadowTakesItsBones() {
        let caster = ShadowCaster(
            cutout: .init(
                uvOffset: SIMD2(0.25, 0.5), uvScale: SIMD2(2, 3), alphaThreshold: 0.4
            ),
            bones: (SIMD4(0.1, 0.2, 0.3, 1), SIMD4(1, 2, 3, 0)), treeClock: 12
        )
        let uniforms = caster.uniforms(lightViewProjection: matrix_identity_float4x4)
        #expect(uniforms.treeBoneAmplitude == SIMD4(0.1, 0.2, 0.3, 1))
        #expect(uniforms.treeBoneFrequency == SIMD4(1, 2, 3, 12))
        #expect(uniforms.uvOffset == SIMD2(0.25, 0.5))
        #expect(uniforms.uvScale == SIMD2(2, 3))
        #expect(uniforms.alphaThreshold == 0.4)
    }
}
