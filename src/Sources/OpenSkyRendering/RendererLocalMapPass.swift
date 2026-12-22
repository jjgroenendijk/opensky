// The local map's image pass: after the scene, its colour is copied and drawn back as
// grey shading with edge lines, cut by the fog and a corner vignette. See
// docs/skyrim/ui/local-map.md.

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// The pipeline, the uniform ring, and the fog texture of the local map's image pass.
final class LocalMapLookPass {
    let pipeline: any MTLRenderPipelineState
    let uniformBuffer: any MTLBuffer
    /// The fog grid the texture holds; rebuilt when the grid changes.
    private(set) var fog: (grid: LocalMapFogGrid, texture: any MTLTexture)?

    static let uniformStride = (MemoryLayout<LocalMapLookUniforms>.size + 0xFF) & -0x100

    init(
        device: any MTLDevice,
        library: any MTLLibrary,
        compiler: PipelineCache,
        pixelFormat: MTLPixelFormat
    ) throws {
        let vertex = MTL4LibraryFunctionDescriptor()
        vertex.library = library
        vertex.name = "skyVertex"
        let fragment = MTL4LibraryFunctionDescriptor()
        fragment.library = library
        fragment.name = "localMapLookFragment"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "LocalMapLook"
        descriptor.vertexFunctionDescriptor = vertex
        descriptor.fragmentFunctionDescriptor = fragment
        descriptor.colorAttachments[0].pixelFormat = pixelFormat
        pipeline = try compiler.makeRenderPipelineState(descriptor: descriptor)
        guard
            let buffer = device.makeBuffer(
                length: Self.uniformStride * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            )
        else { throw RendererError.bufferAllocationFailed }
        buffer.label = "LocalMapLookUniforms"
        uniformBuffer = buffer
    }

    /// The fog texture for `grid`, made and made resident when the grid changed.
    func fogTexture(
        _ grid: LocalMapFogGrid, device: any MTLDevice, residency: TargetResidency
    ) -> (any MTLTexture)? {
        if let fog, fog.grid == grid { return fog.texture }
        guard grid.columns > 0, grid.rows > 0, grid.alphas.count == grid.columns * grid.rows
        else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: grid.columns, height: grid.rows, mipmapped: false
        )
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.label = "LocalMapFog"
        grid.alphas.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe texture.replace(
                region: MTLRegionMake2D(0, 0, grid.columns, grid.rows), mipmapLevel: 0,
                withBytes: base, bytesPerRow: grid.columns
            )
        }
        residency.replace(fog.map { [$0.texture] } ?? [], with: [texture])
        fog = (grid, texture)
        return texture
    }
}

extension Renderer {
    /// The scene's water; a perspective map of a small world leaves out the distant water.
    var drawnWater: [WaterDrawItem] {
        frameInput.hidesDistantWater ? scene.water.filter { !$0.isDistant } : scene.water
    }

    /// The look reads the scene's depth, so the scene pass stores it.
    var drawsLocalMapLook: Bool { frameInput.localMapLook != nil }

    /// The local map shows every static from an eye far above them, so nothing fades there.
    var sceneReferenceFades: ReferenceFadeDistances {
        frameInput.localMapLook == nil ? referenceFades : .off
    }

    /// Ends the scene encoder, copies its colour, and opens a new encoder with the local
    /// map's look drawn over the target.
    /// Without a local map look it leaves `state` as it is. False when an encoder failed.
    func encodeLocalMapLook(
        descriptor: MTL4RenderPassDescriptor,
        frameOffset: Int,
        state: inout ScenePassState
    ) -> Bool {
        guard let look = frameInput.localMapLook else { return true }
        state.encoder.endEncoding()
        markScenePassSegment(next: .imageSpace)
        guard
            let target = descriptor.colorAttachments[0].texture,
            let copy = imageSpacePass.copyTarget(matching: target, residency: targetResidency),
            let blit = commandBuffer.makeComputeCommandEncoder()
        else { return false }
        blit.label = "LocalMapCopy"
        blit.barrier(afterQueueStages: .fragment, beforeStages: .blit, visibilityOptions: .device)
        blit.copy(sourceTexture: target, destinationTexture: copy)
        blit.barrier(afterStages: .blit, beforeQueueStages: .fragment, visibilityOptions: .device)
        blit.endEncoding()
        guard
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: Self.compositeDescriptor(
                    after: descriptor, keepsDepth: upscale.collectsMotionDraws
                )
            )
        else { return false }
        bindScenePassFrameArguments(encoder: encoder, frameOffset: frameOffset)
        encoder.label = "Local Map Look"
        let pass = imageSpacePass.localMap
        var uniforms = localMapUniforms(look)
        let fogTexture = look.fog.flatMap {
            pass.fogTexture($0, device: target.device, residency: targetResidency)
        }
        if fogTexture == nil { uniforms.fogSize.z = 0 }
        let offset = LocalMapLookPass.uniformStride * state.slot
        unsafe pass.uniformBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<LocalMapLookUniforms>.size)
        argumentTable.setAddress(
            pass.uniformBuffer.gpuAddress + UInt64(offset),
            index: BufferIndex.imageSpaceUniforms.rawValue
        )
        argumentTable.setTexture(copy.gpuResourceID, index: TextureIndex.sceneColor.rawValue)
        argumentTable.setTexture(
            (fogTexture ?? copy).gpuResourceID, index: TextureIndex.localMapFog.rawValue
        )
        encoder.setRenderPipelineState(pass.pipeline)
        encoder.setDepthStencilState(uiResources.depthState)
        encoder.setCullMode(.none)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setDepthStencilState(depthState)
        var next = ScenePassState(encoder: encoder, slot: state.slot, frustum: state.frustum)
        next.drawCursor = state.drawCursor
        next.instanceCursor = state.instanceCursor
        next.stats = state.stats
        state = next
        return true
    }

    /// Maps the screen's uv to the ground through this frame's view without perspective.
    private func localMapUniforms(_ look: LocalMapLook) -> LocalMapLookUniforms {
        let inverse = (sceneProjection * frameInput.view.viewMatrix()).inverse
        func ground(_ uv: SIMD2<Float>) -> SIMD2<Float> {
            let clip = SIMD4<Float>(uv.x * 2 - 1, 1 - uv.y * 2, 0.5, 1)
            let world = inverse * clip
            return SIMD2(world.x, world.y) / world.w
        }
        let origin = ground(.zero)
        var uniforms = LocalMapLookUniforms()
        uniforms.worldAtOrigin = SIMD4(lowHalf: origin, highHalf: ground(SIMD2(1, 0)) - origin)
        uniforms.worldAcrossV = SIMD4(lowHalf: ground(SIMD2(0, 1)) - origin, highHalf: .zero)
        if let grid = look.fog {
            let inverseSpacing = 1 / simd_max(grid.spacing, SIMD2(repeating: 1))
            uniforms.fogGrid = SIMD4(lowHalf: grid.origin, highHalf: inverseSpacing)
            uniforms.fogSize = SIMD4(Float(grid.columns), Float(grid.rows), 1, 0)
        }
        return uniforms
    }
}
