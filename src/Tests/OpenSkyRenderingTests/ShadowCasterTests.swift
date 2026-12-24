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
                uvOffset: SIMD2(0.25, 0.5), uvScale: SIMD2(2, 3), alphaThreshold: 0.4,
                readsVertexAlpha: true
            ),
            bones: TreeBoneUniforms(
                amplitude: SIMD4(0.1, 0.2, 0.3, 4), frequency: SIMD4(1, 2, 3, 0),
                center: SIMD3(0, 0, 200)
            ),
            trees: .init(clock: 12, camera: SIMD3(7, 8, 9), detailPerUnit: 0.5)
        )
        let uniforms = caster.uniforms(lightViewProjection: matrix_identity_float4x4)
        #expect(uniforms.treeBoneAmplitude == SIMD4(0.1, 0.2, 0.3, 4))
        #expect(uniforms.treeBoneFrequency == SIMD4(1, 2, 3, 12))
        #expect(uniforms.treeBoneShare == SIMD4(0, 0, 200, 0.5))
        #expect(uniforms.cameraPosition == SIMD4(7, 8, 9, 1))
        #expect(uniforms.uvOffset == SIMD2(0.25, 0.5))
        #expect(uniforms.uvScale == SIMD2(2, 3))
        #expect(uniforms.alphaThreshold == 0.4)
        #expect(uniforms.vertexAlphaShare == 1)
    }
}
