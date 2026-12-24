// The game's snow subsurface pass: a compute step over copies of the scene colour and depth,
// right after the opaque draw (docs/skyrim/world/terrain.md#snow-subsurface).

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes

final class SnowSubsurfacePass {
    private let kernel: any MTLComputePipelineState
    private let argumentTable: any MTL4ArgumentTable
    /// The scene colour with the pass applied.
    private(set) var result: (any MTLTexture)?
    /// This frame runs the pass.
    var runs = false
    /// The snow drawn now goes through the pass, so it stores its sheen for it.
    var isCollecting = false

    init(library: any MTLLibrary, compiler: PipelineCache) throws {
        kernel = try PostHistoryPass.kernel("snowSubsurface", library: library, compiler: compiler)
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = BufferIndex.frameUniforms.rawValue + 1
        table.maxTextureBindCount = PostComputeTextureIndex.output.rawValue + 1
        argumentTable = try compiler.device.makeArgumentTable(descriptor: table)
    }

    /// Makes the result match `target`. False when the texture cannot be made, or when the
    /// target has no float alpha, which holds the snow mask.
    func prepare(matching target: any MTLTexture, residency: TargetResidency) -> Bool {
        guard target.pixelFormat == .rgba16Float else { return false }
        if let result, result.width == target.width, result.height == target.height {
            return true
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: target.width, height: target.height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        guard let made = target.device.makeTexture(descriptor: descriptor) else { return false }
        made.label = "SnowSubsurface"
        residency.replace([result].compactMap(\.self), with: [made])
        result = made
        return true
    }

    /// Changes the snow of `scene`, writes it to `result`, and copies that to `target`.
    /// The barriers keep it behind the copies and the final copy behind the dispatch.
    func encode(
        _ encoder: any MTL4ComputeCommandEncoder,
        frameUniforms: UInt64,
        inputs: (scene: any MTLTexture, depth: any MTLTexture),
        target: any MTLTexture
    ) {
        guard let result else { return }
        encoder.barrier(
            afterEncoderStages: .blit, beforeEncoderStages: .dispatch, visibilityOptions: .device
        )
        encoder.setArgumentTable(argumentTable)
        argumentTable.setAddress(frameUniforms, index: BufferIndex.frameUniforms.rawValue)
        let textures: [(any MTLTexture, PostComputeTextureIndex)] = [
            (inputs.scene, .scene), (inputs.depth, .depth), (result, .output)
        ]
        for (texture, index) in textures {
            argumentTable.setTexture(texture.gpuResourceID, index: index.rawValue)
        }
        encoder.setComputePipelineState(kernel)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: result.width, height: result.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        encoder.barrier(
            afterEncoderStages: .dispatch, beforeEncoderStages: .blit, visibilityOptions: .device
        )
        encoder.copy(sourceTexture: result, destinationTexture: target)
    }
}

extension Renderer {
    /// Decides whether this frame's snow takes the pass; the scene pass then stores its depth.
    func planSnowSubsurface() {
        imageSpacePass.snowSubsurface.runs = SnowFrameRules.runsSubsurface(
            settings: postEffects, improvedSnow: surfaceFeatures.improvedSnow,
            sceneHasSnow: sceneDrawsSnow,
            readsDepth: colorPixelFormat == .rgba16Float && waterDepth.unproject != nil
                && !isRenderDebugActive && frameInput.orthographicWidth == nil
                && effects.loadingCover == nil
        )
    }

    /// Whether this frame's composite adds the snow rim and the sparkles.
    func compositeAddsSnow(fog: FrameFog) -> Bool {
        SnowFrameRules.compositeAddsSnow(
            fogged: fog.enabled != 0,
            ambientOcclusion: postEffects.ambientOcclusion && effects.loadingCover == nil
        )
    }

    /// Runs the pass on the copies the split just made; the water then reads its result.
    func encodeSnowSubsurface(
        _ encoder: any MTL4ComputeCommandEncoder, target: any MTLTexture, frameOffset: Int
    ) {
        let pass = imageSpacePass.snowSubsurface
        guard
            let scene = waterDepth.colorCopy, let depth = waterDepth.copy,
            pass.prepare(matching: target, residency: targetResidency)
        else { return }
        pass.encode(
            encoder, frameUniforms: frameUniformBuffer.gpuAddress + UInt64(frameOffset),
            inputs: (scene, depth), target: target
        )
        markComputeStep(.snowSubsurface, encoder: encoder)
        waterDepth.snowColour = pass.result
    }
}
