// The quarter-size blurs of the split image-space pass: the bloom
// (docs/skyrim/rendering/image-space-chain.md#bloom), the depth of field's blurred copy
// (docs/skyrim/rendering/post-effects.md#the-games-blur), and the full-screen blur.

import Metal
import OpenSkyShaderTypes

extension Renderer {
    /// Blurs the bloom at quarter size for the composite to add. Without its targets the
    /// frame draws no bloom.
    func encodeBloom(
        _ encoder: any MTL4ComputeCommandEncoder,
        grade: inout ImageSpaceGrade,
        scene: any MTLTexture,
        slot: Int
    ) {
        guard grade.uniforms.bloom.z > 0 else { return }
        let pass = imageSpacePass.bloom
        guard pass.prepare(matching: scene, residency: targetResidency), let result = pass.result
        else {
            grade.uniforms.bloom = .zero
            return
        }
        encoder.barrier(
            afterEncoderStages: [.blit, .dispatch], beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
        pass.encode(encoder, uniforms: imageSpaceUniformAddress(slot: slot), scene: scene)
        markComputeStep(.bloom, encoder: encoder)
        argumentTable.setTexture(result.gpuResourceID, index: TextureIndex.postBloom.rawValue)
    }

    /// Blurs the quarter-size copy the depth of field mixes in. Without its targets the
    /// frame draws no depth of field.
    func encodeDepthOfField(
        _ encoder: any MTL4ComputeCommandEncoder,
        post: inout PostEffectUniforms?,
        inputs: (depth: any MTLTexture, scene: any MTLTexture),
        slot: Int
    ) {
        let flag = UInt32(PostEffectFlag.depthOfField.rawValue)
        guard var uniforms = post, uniforms.effects & flag != 0 else { return }
        let pass = imageSpacePass.depthOfField
        guard
            pass.prepare(matching: inputs.scene, residency: targetResidency),
            let result = pass.result
        else {
            uniforms.effects &= ~flag
            post = uniforms
            return
        }
        encoder.barrier(
            afterEncoderStages: [.blit, .dispatch], beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
        pass.encode(
            encoder, uniforms: imageSpaceUniformAddress(slot: slot), scene: inputs.scene,
            depth: inputs.depth
        )
        markComputeStep(.depthOfField, encoder: encoder)
        argumentTable.setTexture(
            result.gpuResourceID, index: TextureIndex.postDepthOfField.rawValue
        )
    }

    /// The two blurs that read only the scene colour.
    func encodeBloomAndScreenBlur(
        _ encoder: any MTL4ComputeCommandEncoder,
        grade: inout ImageSpaceGrade,
        scene: any MTLTexture,
        slot: Int
    ) {
        encodeBloom(encoder, grade: &grade, scene: scene, slot: slot)
        encodeScreenBlur(encoder, grade: &grade, scene: scene, slot: slot)
    }

    /// Blurs the quarter-size copy the full-screen blur shows. Without its targets the frame
    /// draws no full-screen blur.
    func encodeScreenBlur(
        _ encoder: any MTL4ComputeCommandEncoder,
        grade: inout ImageSpaceGrade,
        scene: any MTLTexture,
        slot: Int
    ) {
        guard grade.uniforms.grading.w > 0 else { return }
        let pass = imageSpacePass.screenBlur
        guard pass.prepare(matching: scene, residency: targetResidency), let result = pass.result
        else {
            grade.uniforms.grading.w = 0
            return
        }
        encoder.barrier(
            afterEncoderStages: [.blit, .dispatch], beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
        pass.encode(encoder, uniforms: imageSpaceUniformAddress(slot: slot), scene: scene)
        markComputeStep(.screenBlur, encoder: encoder)
        argumentTable.setTexture(result.gpuResourceID, index: TextureIndex.postScreenBlur.rawValue)
    }

    private func imageSpaceUniformAddress(slot: Int) -> UInt64 {
        imageSpacePass.uniformBuffer.gpuAddress
            + UInt64(ImageSpacePassResources.uniformStride * slot)
    }
}
