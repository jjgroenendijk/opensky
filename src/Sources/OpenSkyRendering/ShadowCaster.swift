// What one shadow draw takes from its caster.

import OpenSkyShaderTypes
import simd

struct ShadowCaster {
    /// The terrain's own; a mesh takes its matrices from its instances.
    var modelMatrix = matrix_identity_float4x4
    let cutout: Cutout
    /// The turning bones of a skinned tree, as the scene pass draws them.
    var bones: TreeBoneUniforms = (.zero, .zero)
    var treeClock: Float = 0

    /// The holes that the material's alpha test cuts.
    struct Cutout {
        let uvOffset: SIMD2<Float>
        let uvScale: SIMD2<Float>
        /// 0 cuts nothing.
        let alphaThreshold: Float
    }

    func uniforms(lightViewProjection: float4x4) -> ShadowDrawUniforms {
        var frequency = bones.frequency
        frequency.w = treeClock
        return ShadowDrawUniforms(
            lightViewProjection: lightViewProjection,
            modelMatrix: modelMatrix,
            uvOffset: cutout.uvOffset,
            uvScale: cutout.uvScale,
            alphaThreshold: cutout.alphaThreshold,
            treeBoneAmplitude: bones.amplitude,
            treeBoneFrequency: frequency
        )
    }
}
