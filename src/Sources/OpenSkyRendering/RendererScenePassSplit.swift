// Splitting the scene pass: the encoder ends, attachments are copied, and a second
// encoder continues on the same targets. Water reads the depth copy and, for its
// screen-space reflections, the colour copy; refraction shapes read the colour copy.

import Metal

/// The attachment to copy, and where the renderer keeps the copy between frames.
struct ScenePassCopy {
    let source: any MTLTexture
    let target: ReferenceWritableKeyPath<Renderer, any MTLTexture?>
    let label: String
}

/// What one split copies, and which passes run on the copies.
struct ScenePassSplit {
    let copies: [ScenePassCopy]
    var snowSubsurface = false
    var ambientOcclusion = false
}

extension Renderer {
    /// Nil when the copy or the second encoder cannot be made; the frame is then dropped.
    func splitScenePass(
        descriptor: MTL4RenderPassDescriptor,
        state: ScenePassState,
        frameOffset: Int,
        split: ScenePassSplit
    ) -> ScenePassState? {
        state.encoder.endEncoding()
        if split.ambientOcclusion, let depth = descriptor.depthAttachment.texture {
            markScenePassSegment(next: .motion)
            guard encodeWorldMotion(sceneDepth: depth, state: state) else { return nil }
        }
        markScenePassSegment(next: .world)
        let copies = split.copies
        let targets = copies.compactMap {
            keptCopy(matching: $0.source, at: $0.target, label: $0.label)
        }
        guard
            let label = copies.first?.label, targets.count == copies.count,
            let blit = commandBuffer.makeComputeCommandEncoder()
        else { return nil }
        blit.label = "\(label)Copy"
        blit.barrier(
            afterQueueStages: .fragment, beforeStages: [.blit, .dispatch],
            visibilityOptions: .device
        )
        for (copy, target) in zip(copies, targets) {
            blit.copy(sourceTexture: copy.source, destinationTexture: target)
        }
        if split.snowSubsurface, let target = descriptor.colorAttachments[0].texture {
            encodeSnowSubsurface(blit, target: target, frameOffset: frameOffset)
        }
        if split.ambientOcclusion {
            encodeAmbientOcclusion(blit, slot: state.slot)
        }
        blit.barrier(
            afterStages: [.blit, .dispatch], beforeQueueStages: .fragment,
            visibilityOptions: .device
        )
        blit.endEncoding()
        guard
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: Self.continuingDescriptor(after: descriptor)
            )
        else { return nil }
        bindScenePassFrameArguments(encoder: encoder, frameOffset: frameOffset)
        encoder.label = label
        encoder.setTriangleFillMode(state.fillMode)
        return state.continued(in: encoder)
    }

    /// The kept copy when it still matches `source`, else a new one in the residency set.
    func keptCopy(
        matching source: any MTLTexture,
        at path: ReferenceWritableKeyPath<Renderer, any MTLTexture?>,
        label: String
    ) -> any MTLTexture? {
        if
            let copy = self[keyPath: path], copy.width == source.width,
            copy.height == source.height, copy.pixelFormat == source.pixelFormat
        {
            return copy
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: source.pixelFormat, width: source.width, height: source.height,
            mipmapped: false
        )
        descriptor.usage = .shaderRead
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.label = "\(label)Copy"
        targetResidency.replace(self[keyPath: path].map { [$0] } ?? [], with: [texture])
        self[keyPath: path] = texture
        return texture
    }

    /// The same targets, loading the color, depth, and stencil drawn so far and keeping them.
    static func continuingDescriptor(
        after descriptor: MTL4RenderPassDescriptor
    ) -> MTL4RenderPassDescriptor {
        let next = MTL4RenderPassDescriptor()
        next.colorAttachments[0].texture = descriptor.colorAttachments[0].texture
        next.colorAttachments[0].loadAction = .load
        next.colorAttachments[0].storeAction = .store
        next.depthAttachment.texture = descriptor.depthAttachment.texture
        next.depthAttachment.loadAction = .load
        next.depthAttachment.storeAction = .store
        next.stencilAttachment.texture = descriptor.stencilAttachment.texture
        next.stencilAttachment.loadAction = .load
        next.stencilAttachment.storeAction = .store
        return next
    }
}
