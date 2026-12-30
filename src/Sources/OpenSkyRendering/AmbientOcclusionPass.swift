// The game's ambient occlusion, between the opaque surfaces and everything that blends: so
// water, particles, and the first-person arms are never darkened. The compute steps run where
// the scene pass splits; after the decals a fullscreen triangle darkens the picture
// (docs/skyrim/rendering/ambient-occlusion.md#the-games-occlusion-steps).

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// The pipelines, the uniform ring, and the targets of the occlusion.
final class AmbientOcclusionPass {
    /// What the steps read of this frame.
    struct Inputs {
        let uniforms: UInt64
        let depth: any MTLTexture
        let motion: any MTLTexture
    }

    private struct Targets {
        let pyramid: any MTLTexture
        /// The blended value and its depth share; the two swap each frame.
        let history: [any MTLTexture]
        let scratch: any MTLTexture
        let result: any MTLTexture

        var all: [any MTLTexture] {
            history + [pyramid, scratch, result]
        }
    }

    static let uniformStride = (MemoryLayout<OcclusionUniforms>.size + 0xFF) & -0x100

    /// Whether this frame has the occlusion; decided before the scene pass.
    var runs = false
    let uniformBuffer: any MTLBuffer
    let apply: any MTLRenderPipelineState
    private let pyramid: any MTLComputePipelineState
    private let trace: any MTLComputePipelineState
    private let blend: any MTLComputePipelineState
    private let blurAcross: any MTLComputePipelineState
    private let blurDown: any MTLComputePipelineState
    private let argumentTable: any MTL4ArgumentTable
    private var targets: Targets?
    private var current = 0
    private var lastFrame: Int?

    var result: (any MTLTexture)? {
        targets?.result
    }

    /// The blended value before the blur, for a test.
    var blended: (any MTLTexture)? {
        targets?.history[1 - current]
    }

    init(library: any MTLLibrary, compiler: PipelineCache, apply: any MTLRenderPipelineState)
        throws
    {
        self.apply = apply
        func kernel(_ name: String) throws -> any MTLComputePipelineState {
            try PostHistoryPass.kernel(name, library: library, compiler: compiler)
        }
        pyramid = try kernel("occlusionDepthPyramid")
        trace = try kernel("occlusionTrace")
        blend = try kernel("occlusionBlend")
        blurAcross = try kernel("occlusionBlurAcross")
        blurDown = try kernel("occlusionBlurDown")
        uniformBuffer = try GPUFactory.makeUniformBuffer(
            device: compiler.device, length: Self.uniformStride * GPUFactory.maxFramesInFlight,
            label: "OcclusionUniforms"
        )
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = BufferIndex.postEffectUniforms.rawValue + 1
        table.maxTextureBindCount = PostComputeTextureIndex.motion.rawValue + 1
        argumentTable = try compiler.device.makeArgumentTable(descriptor: table)
    }

    func historyHolds(frame: Int) -> Bool {
        targets != nil && lastFrame == frame - 1
    }

    /// Makes the targets match `depth`. False when a texture cannot be made.
    func prepare(matching depth: any MTLTexture, residency: TargetResidency) -> Bool {
        if let targets, targets.result.width == depth.width, targets.result.height == depth.height {
            return true
        }
        let size = (width: depth.width, height: depth.height)
        let half = (width: max(size.width / 2, 1), height: max(size.height / 2, 1))
        func make(
            _ format: MTLPixelFormat, _ size: (width: Int, height: Int), _ label: String,
            mipmapped: Bool = false
        ) -> (any MTLTexture)? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: size.width, height: size.height, mipmapped: mipmapped
            )
            descriptor.mipmapLevelCount = min(
                PostSurfacePass.pyramidLevels, descriptor.mipmapLevelCount
            )
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            let texture = depth.device.makeTexture(descriptor: descriptor)
            texture?.label = label
            return texture
        }
        guard
            let pyramid = make(.r32Float, half, "OcclusionDepthPyramid", mipmapped: true),
            let first = make(.rgba8Unorm, size, "OcclusionHistoryA"),
            let second = make(.rgba8Unorm, size, "OcclusionHistoryB"),
            let scratch = make(.r16Float, size, "OcclusionScratch"),
            let result = make(.r16Float, size, "OcclusionResult")
        else { return false }
        let made = Targets(
            pyramid: pyramid, history: [first, second], scratch: scratch, result: result
        )
        residency.replace(targets?.all ?? [], with: made.all)
        targets = made
        lastFrame = nil
        return true
    }

    /// Encodes the steps for `frame`; `afterTrace` runs before the blur, to time them apart.
    func encode(
        _ encoder: any MTL4ComputeCommandEncoder, inputs: Inputs, frame: Int,
        afterTrace: () -> Void = {}
    ) {
        guard let targets else { return }
        let (now, last) = (targets.history[current], targets.history[1 - current])
        encoder.setArgumentTable(argumentTable)
        argumentTable.setAddress(inputs.uniforms, index: BufferIndex.postEffectUniforms.rawValue)
        bind(inputs.depth, .depth)
        bind(inputs.motion, .motion)
        bind(targets.pyramid, .depthPyramid)
        dispatch(encoder, pyramid, over: targets.pyramid)
        bind(targets.scratch, .output)
        dispatch(encoder, trace, over: targets.result)
        bind(targets.scratch, .source)
        bind(last, .history)
        bind(now, .output)
        dispatch(encoder, blend, over: targets.result)
        afterTrace()
        bind(now, .history)
        bind(now, .source)
        bind(targets.scratch, .output)
        dispatch(encoder, blurAcross, over: targets.result)
        bind(targets.scratch, .source)
        bind(targets.result, .output)
        dispatch(encoder, blurDown, over: targets.result)
        current = 1 - current
        lastFrame = frame
    }

    private func bind(_ texture: any MTLTexture, _ index: PostComputeTextureIndex) {
        argumentTable.setTexture(texture.gpuResourceID, index: index.rawValue)
    }

    /// One step over every pixel; a barrier keeps the next step behind it.
    private func dispatch(
        _ encoder: any MTL4ComputeCommandEncoder, _ pipeline: any MTLComputePipelineState,
        over target: any MTLTexture
    ) {
        encoder.setComputePipelineState(pipeline)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: target.width, height: target.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        encoder.barrier(
            afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
    }
}

extension OcclusionUniforms {
    /// The game's values for one frame. `depthTerms` is `WaterDepthState.unproject`.
    init(
        projection: float4x4, view: float4x4, depthTerms: SIMD2<Float>, armsDepth: Float,
        frame: Int, holdsHistory: Bool
    ) {
        let reach = PostEffectSettings.ambientOcclusionRadius
        let nearest = max(PostEffectSettings.ambientOcclusionNearestTap, armsDepth)
        var toWorld = view.inverse
        toWorld.columns.3 = SIMD4(0, 0, 0, 1)
        self.init(
            viewToWorld: toWorld,
            projection: SIMD4(
                projection.columns.0.x, projection.columns.1.y,
                -projection.columns.2.x, -projection.columns.2.y
            ),
            viewDepth: SIMD4(
                depthTerms.x, depthTerms.y, depthTerms.y / (nearest + depthTerms.x),
                Float(frame % 1024)
            ),
            taps: SIMD4(
                reach, PostEffectSettings.ambientOcclusionIntensity / pow(reach, 6),
                PostEffectSettings.ambientOcclusionBias,
                PostEffectSettings.ambientOcclusionContrastExponent
            ),
            history: SIMD4(
                PostEffectSettings.ambientOcclusionHistoryDifference,
                PostEffectSettings.ambientOcclusionHistoryDepth, holdsHistory ? 1 : 0, 0
            )
        )
    }
}

extension Renderer {
    /// Decides whether this frame has the occlusion. It needs a perspective depth, and a
    /// cover lights its few shapes alone, with no world to darken.
    func planAmbientOcclusion() {
        imageSpacePass.occlusion.runs = postEffects.ambientOcclusion
            && waterDepth.unproject != nil && !isRenderDebugActive
            && frameInput.orthographicWidth == nil && effects.loadingCover == nil
    }

    private func occlusionUniformAddress(slot: Int) -> UInt64 {
        imageSpacePass.occlusion.uniformBuffer.gpuAddress
            + UInt64(AmbientOcclusionPass.uniformStride * slot)
    }

    /// Runs the compute steps on the depth copy the split just made.
    func encodeAmbientOcclusion(_ encoder: any MTL4ComputeCommandEncoder, slot: Int) {
        let pass = imageSpacePass.occlusion
        guard
            let depth = waterDepth.copy, let motion = motion.frame?.target,
            let terms = waterDepth.unproject,
            pass.prepare(matching: depth, residency: targetResidency)
        else {
            pass.runs = false
            return
        }
        var uniforms = OcclusionUniforms(
            projection: sceneProjection, view: frameInput.view.viewMatrix(), depthTerms: terms,
            armsDepth: areFirstPersonArmsVisible ? FirstPersonCamera.depthSlice : 0,
            frame: frameIndex, holdsHistory: pass.historyHolds(frame: frameIndex)
        )
        unsafe pass.uniformBuffer.contents()
            .advanced(by: AmbientOcclusionPass.uniformStride * slot)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<OcclusionUniforms>.size)
        encoder.barrier(
            afterEncoderStages: [.blit, .dispatch], beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
        pass.encode(
            encoder,
            inputs: AmbientOcclusionPass.Inputs(
                uniforms: occlusionUniformAddress(slot: slot), depth: depth, motion: motion
            ),
            frame: frameIndex
        ) {
            markComputeStep(.ambientOcclusion, encoder: encoder)
        }
        markComputeStep(.ambientOcclusionBlur, encoder: encoder)
    }

    /// Darkens the opaque surfaces and their decals, before anything blends over them. Water
    /// shows the ground through a copy, so its copy is made again. False when a split failed.
    func applyAmbientOcclusion(
        descriptor: MTL4RenderPassDescriptor, frameOffset: Int, state: inout ScenePassState
    ) -> Bool {
        let pass = imageSpacePass.occlusion
        guard pass.runs, let result = pass.result else { return true }
        let encoder = state.encoder
        argumentTable.setAddress(
            occlusionUniformAddress(slot: state.slot),
            index: BufferIndex.postEffectUniforms.rawValue
        )
        argumentTable.setTexture(result.gpuResourceID, index: TextureIndex.postOcclusion.rawValue)
        encoder.setRenderPipelineState(pass.apply)
        encoder.setDepthStencilState(uiResources.depthState)
        encoder.setCullMode(.none)
        encoder.setTriangleFillMode(.fill)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setTriangleFillMode(state.fillMode)
        encoder.setDepthStencilState(depthState)
        return refreshWaterColour(
            descriptor: descriptor, frameOffset: frameOffset, state: &state
        )
    }
}
