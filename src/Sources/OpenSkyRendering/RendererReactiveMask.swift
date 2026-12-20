// The temporal scaler's reactive mask: particles, water, and blended surfaces change without
// motion vectors of their own, so MetalFX would blend their old look into the frame as a
// trail. Each particle draws again into the mask with its cover, the held-out stencil bit
// marks the surfaces, and the scaler trusts this frame where the mask is high.
// See docs/opensky/rendering/upscaling.md.

import Metal
import OpenSkyRenderCore
import OpenSkyShaderTypes

/// One particle draw of the scene pass, kept for the reactive mask.
struct ReactiveParticleDraw {
    /// The bindings a particle draw shares with its effect.
    struct Effect {
        let uniforms: UInt64
        let lights: UInt64
        let palette: MTLResourceID
    }

    let ribbons: Bool
    let instances: UInt64
    let count: Int
    let texture: MTLResourceID
    let effect: Effect
}

extension Renderer {
    /// Clears the mask, then, while the animation clock runs, marks the held-out surfaces and
    /// draws this frame's particles into it. The particles test the scene depth, so one behind
    /// a wall marks nothing. False when no encoder can be made.
    func encodeReactiveMask(_ frame: UpscaleFrame, sceneDepth: any MTLTexture) -> Bool {
        defer { upscale.reactiveDraws.removeAll(keepingCapacity: true) }
        guard let mask = frame.targets.reactive else { return true }
        guard
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: Self.reactiveMaskDescriptor(mask, sceneDepth: sceneDepth)
            )
        else { return false }
        encoder.label = "Reactive Mask"
        guard surfacesAnimate else {
            endMotionEncoder(encoder)
            return true
        }
        encoder.barrier(
            afterQueueStages: Self.upscaleStages, beforeStages: [.vertex, .fragment],
            visibilityOptions: .device
        )
        encoder.setArgumentTable(argumentTable, stages: [.vertex, .fragment])
        encoder.setCullMode(.none)
        encoder.setRenderPipelineState(upscale.resources.masks.reactiveHeldOut)
        encoder.setDepthStencilState(upscale.resources.masks.heldOutStencilTest)
        encoder.setStencilReferenceValue(MaterialDepthStates.heldOutStencilBit)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setDepthStencilState(upscale.resources.motionDepthState)
        var boundRibbons: Bool?
        for draw in upscale.reactiveDraws {
            if boundRibbons != draw.ribbons {
                encoder.setRenderPipelineState(
                    draw.ribbons
                        ? upscale.resources.masks.reactiveRibbons : upscale.resources.masks
                        .reactiveParticles
                )
                boundRibbons = draw.ribbons
            }
            argumentTable.setAddress(draw.instances, index: BufferIndex.particleInstances.rawValue)
            argumentTable.setTexture(draw.texture, index: TextureIndex.diffuse.rawValue)
            bind(draw.effect)
            encoder.drawPrimitives(
                primitiveType: .triangle, vertexStart: 0, vertexCount: 6,
                instanceCount: draw.count
            )
        }
        endMotionEncoder(encoder)
        return true
    }

    static func reactiveMaskDescriptor(
        _ mask: any MTLTexture, sceneDepth: any MTLTexture
    ) -> MTL4RenderPassDescriptor {
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = mask
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].clearColor = MTLClearColor(
            red: 0, green: 0, blue: 0, alpha: 0
        )
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.depthAttachment.texture = sceneDepth
        descriptor.depthAttachment.loadAction = .load
        descriptor.depthAttachment.storeAction = .store
        descriptor.stencilAttachment.texture = sceneDepth
        descriptor.stencilAttachment.loadAction = .load
        descriptor.stencilAttachment.storeAction = .store
        return descriptor
    }
}

extension Renderer {
    /// Runs the thin-feature hold on the scaler's output and returns what the composite
    /// shows: the hold's result, or the output itself when the targets have no hold.
    func encodeThinFeatureHold(
        _ frame: UpscaleFrame, sceneDepth: any MTLTexture, uniforms: UInt64
    ) -> (any MTLTexture)? {
        let targets = frame.targets
        guard
            let result = targets.held.first, let past = targets.held.last,
            let stencil = targets.stencil(of: sceneDepth), let motion = targets.motion,
            let reactive = targets.reactive
        else { return targets.output }
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return nil }
        encoder.label = "Thin Feature Hold"
        encoder.barrier(
            afterQueueStages: Self.upscaleStages, beforeStages: .dispatch,
            visibilityOptions: .device
        )
        let table = upscale.resources.masks.thinHoldArguments
        encoder.setArgumentTable(table)
        table.setAddress(uniforms, index: BufferIndex.motionUniforms.rawValue)
        let bindings: [(any MTLTexture, ThinHoldTextureIndex)] = [
            (targets.output, .scaled), (past, .history), (motion, .motion),
            (stencil, .stencil), (reactive, .reactive), (result, .output)
        ]
        for (texture, index) in bindings {
            table.setTexture(texture.gpuResourceID, index: index.rawValue)
        }
        encoder.setComputePipelineState(upscale.resources.masks.thinHold)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: result.width, height: result.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        encoder.barrier(
            afterStages: .dispatch, beforeQueueStages: Self.upscaleStages,
            visibilityOptions: .device
        )
        encoder.endEncoding()
        targets.swapHeld()
        return result
    }
}
