// What one shadow draw takes from its caster.

import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

struct ShadowCaster {
    /// The terrain's own; a mesh takes its matrices from its instances.
    var modelMatrix = matrix_identity_float4x4
    let material: RenderMaterial
    /// The turning bones of a skinned tree, as the scene pass draws them.
    var bones: TreeBoneUniforms = (.zero, .zero)
    var treeClock: Float = 0

    func uniforms(lightViewProjection: float4x4) -> ShadowDrawUniforms {
        var frequency = bones.frequency
        frequency.w = treeClock
        return ShadowDrawUniforms(
            lightViewProjection: lightViewProjection,
            modelMatrix: modelMatrix,
            uvOffset: material.uvOffset,
            uvScale: material.uvScale,
            alphaThreshold: material.alphaTestThreshold ?? 0,
            treeBoneAmplitude: bones.amplitude,
            treeBoneFrequency: frequency
        )
    }
}

extension DrawGroup {
    /// The bone motion of a skinned tree; zero for any other group.
    var treeBones: TreeBoneUniforms {
        TreeMotion.boneUniforms(
            instances.first?.treeMotion,
            skinned: mesh.bonePivotBuffer != nil && faceMorph == nil
        )
    }
}
