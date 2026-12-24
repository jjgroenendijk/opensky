// What one shadow draw takes from its caster.

import OpenSkyShaderTypes
import simd

struct ShadowCaster {
    /// The terrain's own; a mesh takes its matrices from its instances.
    var modelMatrix = matrix_identity_float4x4
    let cutout: Cutout
    /// The turning bones of a skinned tree, as the scene pass draws them.
    let bones: TreeBoneUniforms
    let trees: FrameTrees

    /// What every tree of the frame shares.
    struct FrameTrees {
        let clock: Float
        let camera: SIMD3<Float>
        let detailPerUnit: Float
    }

    /// The holes that the material's alpha test cuts.
    struct Cutout {
        let uvOffset: SIMD2<Float>
        let uvScale: SIMD2<Float>
        /// 0 cuts nothing.
        let alphaThreshold: Float
        /// The vertex alpha is opacity, not the wind weight of a leaf.
        let readsVertexAlpha: Bool
    }

    func uniforms(lightViewProjection: float4x4) -> ShadowDrawUniforms {
        var frequency = bones.frequency
        frequency.w = trees.clock
        return ShadowDrawUniforms(
            lightViewProjection: lightViewProjection,
            modelMatrix: modelMatrix,
            uvOffset: cutout.uvOffset,
            uvScale: cutout.uvScale,
            alphaThreshold: cutout.alphaThreshold,
            vertexAlphaShare: cutout.readsVertexAlpha ? 1 : 0,
            treeBoneAmplitude: bones.amplitude,
            treeBoneFrequency: frequency,
            treeBoneShare: bones.share(detailPerUnit: trees.detailPerUnit),
            cameraPosition: SIMD4(trees.camera, 1)
        )
    }
}
