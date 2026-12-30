// The image-space composite. Most grades read only their own pixel, so one fullscreen
// triangle grades the color in tile memory inside the scene encoder. A grade with blur
// or double vision reads neighbor pixels: the scene encoder then ends, the color is
// copied to a scratch texture, and a second encoder grades the copy back over the
// target. The overlay, SWF, and UI layers then draw ungraded on top. See
// docs/skyrim/rendering/image-space.md.

public import Metal
import MetalKit
import OpenSkyRenderCore
import OpenSkyRenderResources
public import OpenSkyShaderTypes
import QuartzCore
import simd

/// The composite pipelines, their uniform ring, and the scratch targets of the split pass.
public final class ImageSpacePassResources {
    let pipeline: any MTLRenderPipelineState
    /// Grades the pixel in tile memory, so the scene pass needs no copy and no stored depth.
    let tilePipeline: any MTLRenderPipelineState
    public let uniformBuffer: any MTLBuffer
    /// The `PostEffectUniforms` per frame slot.
    let postUniformBuffer: any MTLBuffer
    /// The tone-mapping luminance sum and sample count per frame slot.
    public let luminanceBuffer: any MTLBuffer
    /// Sized to the last target; replaced when the target size or format changes.
    private(set) var sceneCopy: any MTLTexture?
    /// The depth the split pass stores between its two encoders. The scene depth is
    /// memoryless, so it cannot outlive one encoder.
    private(set) var storedDepth: any MTLTexture?
    /// The depth copy the post effects read.
    var postEffectDepth: any MTLTexture?
    let occlusion: AmbientOcclusionPass
    let indirectLight: PostHistoryPass
    let reflection: PostHistoryPass
    let volumetricApply: PostHistoryPass
    let imageFlare: ImageFlarePass
    let surface: PostSurfacePass
    let volumetricLight: VolumetricLightPass
    let bloom: QuarterBlurPass
    let depthOfField: QuarterBlurPass
    let screenBlur: QuarterBlurPass
    let localMap: LocalMapLookPass
    let snowSubsurface: SnowSubsurfacePass
    let actorRefraction: ActorRefractionPass

    static let uniformStride = (MemoryLayout<ImageSpaceUniforms>.size + 0xFF) & -0x100
    static let postUniformStride = (MemoryLayout<PostEffectUniforms>.size + 0xFF) & -0x100

    init(
        device: any MTLDevice,
        library: any MTLLibrary,
        compiler: PipelineCache,
        pixelFormat: MTLPixelFormat
    ) throws {
        pipeline = try Self.makePipeline(
            compiler: compiler, library: library, pixelFormat: pixelFormat,
            fragment: "imageSpaceFragment"
        )
        tilePipeline = try Self.makePipeline(
            compiler: compiler, library: library, pixelFormat: pixelFormat,
            fragment: "imageSpaceTileFragment"
        )
        occlusion = try AmbientOcclusionPass(
            library: library, compiler: compiler,
            apply: Self.makePipeline(
                compiler: compiler, library: library, pixelFormat: pixelFormat,
                fragment: "occlusionApplyFragment"
            )
        )
        indirectLight = try PostHistoryPass(.indirectLight, library: library, compiler: compiler)
        reflection = try PostHistoryPass(.reflection, library: library, compiler: compiler)
        volumetricApply = try PostHistoryPass(
            .volumetricLight, library: library, compiler: compiler
        )
        imageFlare = try ImageFlarePass(library: library, compiler: compiler)
        surface = try PostSurfacePass(library: library, compiler: compiler)
        volumetricLight = try VolumetricLightPass(library: library, compiler: compiler)
        bloom = try QuarterBlurPass(.bloom, library: library, compiler: compiler)
        depthOfField = try QuarterBlurPass(.depthOfField, library: library, compiler: compiler)
        screenBlur = try QuarterBlurPass(.screenBlur, library: library, compiler: compiler)
        snowSubsurface = try SnowSubsurfacePass(library: library, compiler: compiler)
        actorRefraction = try ActorRefractionPass(
            library: library, compiler: compiler, pixelFormat: pixelFormat
        )
        localMap = try LocalMapLookPass(
            device: device, library: library, compiler: compiler, pixelFormat: pixelFormat
        )
        guard
            let buffer = device.makeBuffer(
                length: Self.uniformStride * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            )
        else { throw RendererError.bufferAllocationFailed }
        buffer.label = "ImageSpaceUniforms"
        uniformBuffer = buffer
        guard
            let post = device.makeBuffer(
                length: Self.postUniformStride * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            )
        else { throw RendererError.bufferAllocationFailed }
        post.label = "PostEffectUniforms"
        postUniformBuffer = post
        guard
            let luminance = device.makeBuffer(
                length: Self.luminanceStride * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            )
        else { throw RendererError.bufferAllocationFailed }
        luminance.label = "ImageSpaceLuminance"
        unsafe luminance.contents().initializeMemory(
            as: UInt8.self, repeating: 0, count: luminance.length
        )
        luminanceBuffer = luminance
    }

    /// A sum and a sample count per screen quarter.
    static let luminanceStride = 2 * EyeAdaptationQuarters.count * MemoryLayout<UInt32>.stride

    /// The slot's luminance sums from the frame that last used it, cleared for this frame.
    func takeLuminance(slot: Int) -> MeasuredLuminance {
        let count = 2 * EyeAdaptationQuarters.count
        let values = unsafe luminanceBuffer.contents().advanced(by: Self.luminanceStride * slot)
            .bindMemory(to: UInt32.self, capacity: count)
        let taken = (0 ..< count).map { unsafe values[$0] }
        for index in 0 ..< count {
            unsafe values[index] = 0
        }
        return MeasuredLuminance(counters: taken)
    }

    private static func makePipeline(
        compiler: PipelineCache,
        library: any MTLLibrary,
        pixelFormat: MTLPixelFormat,
        fragment: String
    ) throws -> any MTLRenderPipelineState {
        let vertex = MTL4LibraryFunctionDescriptor()
        vertex.library = library
        vertex.name = "skyVertex"
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.library = library
        fragmentFunction.name = fragment
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "ImageSpaceComposite"
        descriptor.vertexFunctionDescriptor = vertex
        descriptor.fragmentFunctionDescriptor = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = pixelFormat
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    /// A copy target matching `target`, made resident in `residency` when it is new.
    func copyTarget(
        matching target: any MTLTexture,
        residency: TargetResidency
    ) -> any MTLTexture? {
        if let sceneCopy, Self.matches(sceneCopy, target, format: target.pixelFormat) {
            return sceneCopy
        }
        let texture = Self.makeTarget(
            matching: target, format: target.pixelFormat, usage: .shaderRead,
            label: "ImageSpaceSceneCopy"
        )
        sceneCopy = Self.replace(sceneCopy, with: texture, residency: residency)
        return texture
    }

    /// A stored depth-stencil target the size of `target`, made resident when it is new.
    func depthTarget(
        matching target: any MTLTexture,
        residency: TargetResidency
    ) -> any MTLTexture? {
        let format = MTLPixelFormat.depth32Float_stencil8
        if let storedDepth, Self.matches(storedDepth, target, format: format) {
            return storedDepth
        }
        let texture = Self.makeTarget(
            matching: target, format: format, usage: [.renderTarget, .shaderRead],
            label: "ImageSpaceStoredDepth"
        )
        storedDepth = Self.replace(storedDepth, with: texture, residency: residency)
        return texture
    }

    private static func matches(
        _ texture: any MTLTexture,
        _ target: any MTLTexture,
        format: MTLPixelFormat
    )
        -> Bool
    {
        texture.width == target.width && texture.height == target.height
            && texture.pixelFormat == format
    }

    private static func makeTarget(
        matching target: any MTLTexture,
        format: MTLPixelFormat,
        usage: MTLTextureUsage,
        label: String
    ) -> any MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: target.width, height: target.height, mipmapped: false
        )
        descriptor.usage = usage
        descriptor.storageMode = .private
        let texture = target.device.makeTexture(descriptor: descriptor)
        texture?.label = label
        return texture
    }

    private static func replace(
        _ old: any MTLTexture?,
        with new: any MTLTexture?,
        residency: TargetResidency
    ) -> any MTLTexture? {
        guard let new else { return old }
        residency.replace(old.map { [$0] } ?? [], with: [new])
        return new
    }
}

/// The grade one frame draws.
struct ImageSpaceGrade {
    var uniforms: ImageSpaceUniforms
    /// The screen-space effects; nil when none is on.
    let post: PostEffectUniforms?
    /// Blur, double vision, and the screen-space effects sample other pixels, which
    /// tile memory cannot reach.
    let splitsPass: Bool

    init(uniforms: ImageSpaceUniforms, post: PostEffectUniforms? = nil, alwaysSplits: Bool) {
        self.uniforms = uniforms
        self.post = post
        splitsPass = alwaysSplits || post != nil || uniforms.grading.w > 0
            || uniforms.extra.x > 0 || uniforms.radialBlur.x > 0
            || uniforms.bloom.z > 0
    }
}

extension Renderer {
    /// The grade this frame draws, or nil when the pass is off or would change nothing.
    func imageSpaceGrade(descriptor: MTL4RenderPassDescriptor, slot: Int) -> ImageSpaceGrade? {
        let parameters = activeImageSpace
            .resolvingDepthOfFieldTarget(camera: frameInput.view.position).clampedForDisplay
        let toneMaps = frameInput.imageSpace.passEnabled && frameInput.imageSpace.toneMapping
            .enabled
            && ToneMappingState.isActive(parameters.hdr)
        let measured = imageSpacePass.takeLuminance(slot: slot)
        let deltaTime = eyeAdaptationClock.advance(to: CACurrentMediaTime(), paused: false)
        if frameInput.imageSpace.passEnabled, let whole = measured.whole {
            eyeAdaptation.advance(
                measured: whole, speed: parameters.hdr.eyeAdaptSpeed,
                strength: parameters.hdr.eyeAdaptStrength, deltaTime: deltaTime
            )
            eyeQuarters.advance(
                measured: measured.quarters, speed: parameters.hdr.eyeAdaptSpeed,
                strength: parameters.hdr.eyeAdaptStrength, deltaTime: deltaTime
            )
        } else if !frameInput.imageSpace.passEnabled {
            eyeAdaptation.reset()
            eyeQuarters.reset()
        }
        guard let target = descriptor.colorAttachments[0].texture else { return nil }
        let post = postEffectUniforms(parameters)
        let viewProjection = sceneProjection * frameInput.view.viewMatrix()
        let blooms = target.pixelFormat == .rgba16Float && parameters.hdr.bloomScale > 0
        let grades = frameInput.imageSpace.passEnabled
            && (toneMaps || blooms || !parameters.isNeutral)
        guard grades || post != nil else { return nil }
        let toneMapping = ImageSpaceToneMapping(
            white: parameters.hdr.white, mode: toneMaps ? 2 : 1,
            pivots: eyeQuarters.pivots(fallback: eyeAdaptation.adaptedLuminance ?? 0.5),
            exposures: eyeQuarters.exposures,
            headroom: grades ? displayHeadroom.headroom : 1
        )
        var graded = grades ? parameters : .neutral
        if let point = graded.radialBlur.target {
            graded.radialBlur.center = ImageSpaceRadialBlur.screenCentre(
                of: point, viewProjection: viewProjection
            )
        }
        return ImageSpaceGrade(
            uniforms: Self.uniforms(
                graded,
                toneMapping: toneMapping,
                motion: ImageSpaceMotion(
                    blooms: grades && blooms,
                    radialTaps: ImageSpaceMotion.radialTaps(level: postEffects.radialBlurLevel)
                )
            ),
            post: post,
            alwaysSplits: imageSpaceAlwaysSplits
        )
    }

    /// The descriptor the scene pass begins with, and its depth recorded for the readout.
    /// A split grade or a water depth read moves depth and stencil to a stored target,
    /// because the second encoder loads the depth the first one wrote.
    func scenePassDescriptor(
        _ descriptor: MTL4RenderPassDescriptor,
        grade: ImageSpaceGrade?,
        storesDepth: Bool = false
    ) -> MTL4RenderPassDescriptor? {
        lastSceneDepth = descriptor.depthAttachment.texture.map {
            RenderTargetEntry(texture: $0, name: "Scene depth")
        }
        return splitPassDescriptor(descriptor, splits: grade?.splitsPass == true || storesDepth)
    }

    private func splitPassDescriptor(
        _ descriptor: MTL4RenderPassDescriptor,
        splits: Bool
    ) -> MTL4RenderPassDescriptor? {
        guard splits else { return descriptor }
        guard
            let target = descriptor.colorAttachments[0].texture,
            let depth = imageSpacePass.depthTarget(matching: target, residency: targetResidency)
        else { return nil }
        let split = MTL4RenderPassDescriptor()
        split.colorAttachments[0].texture = target
        split.colorAttachments[0].loadAction = descriptor.colorAttachments[0].loadAction
        split.colorAttachments[0].storeAction = .store
        split.colorAttachments[0].clearColor = descriptor.colorAttachments[0].clearColor
        split.depthAttachment.texture = depth
        split.depthAttachment.loadAction = .clear
        split.depthAttachment.storeAction = .store
        split.depthAttachment.clearDepth = descriptor.depthAttachment.clearDepth
        split.stencilAttachment.texture = depth
        split.stencilAttachment.loadAction = .clear
        // The skin decals after the split test the skin bit.
        split.stencilAttachment.storeAction = .store
        split.stencilAttachment.clearStencil = 0
        return split
    }

    /// Draws the grade and restores the scene depth state. False when the split pass
    /// cannot open its second encoder; the frame is then dropped.
    func encodeImageSpaceGrade(
        _ grade: ImageSpaceGrade?,
        descriptor: MTL4RenderPassDescriptor,
        state: inout ScenePassState,
        frameOffset: Int
    ) -> Bool {
        guard let grade else { return true }
        if grade.splitsPass {
            guard
                let graded = encodeImageSpacePass(
                    grade, descriptor: descriptor, state: state, frameOffset: frameOffset
                )
            else { return false }
            state = graded
        } else {
            encodeImageSpaceTile(grade, state: state)
        }
        state.encoder.setDepthStencilState(depthState)
        return true
    }

    /// Grades the frame inside the scene encoder: one fullscreen triangle reads each pixel
    /// from tile memory and writes the graded color back.
    func encodeImageSpaceTile(_ grade: ImageSpaceGrade, state: ScenePassState) {
        bindImageSpaceUniforms(grade, slot: state.slot)
        state.encoder.setRenderPipelineState(imageSpacePass.tilePipeline)
        state.encoder.setDepthStencilState(uiResources.depthState)
        state.encoder.setCullMode(.none)
        state.encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
    }

    /// Ends the scene encoder, copies its color, and opens the second encoder with the
    /// composite drawn. Nil when an encoder cannot be made; the frame is then dropped.
    func encodeImageSpacePass(
        _ grade: ImageSpaceGrade,
        descriptor: MTL4RenderPassDescriptor,
        state: ScenePassState,
        frameOffset: Int
    ) -> ScenePassState? {
        state.encoder.endEncoding()
        if let depth = descriptor.depthAttachment.texture, motion.frame != nil {
            markScenePassSegment(next: .motion)
            guard encodeRestOfMotion(sceneDepth: depth, state: state) else { return nil }
        }
        markScenePassSegment(next: .imageSpace)
        guard
            let target = descriptor.colorAttachments[0].texture,
            let copy = imageSpacePass.copyTarget(matching: target, residency: targetResidency),
            let depthCopy = postEffectDepthCopy(grade, descriptor: descriptor),
            let blit = commandBuffer.makeComputeCommandEncoder()
        else { return nil }
        blit.label = "ImageSpaceCopy"
        // The volumetric grid's dispatch reads the sun cascades the shadow pass drew.
        blit.barrier(
            afterQueueStages: .fragment, beforeStages: [.blit, .dispatch],
            visibilityOptions: .device
        )
        blit.copy(sourceTexture: target, destinationTexture: copy)
        var post = grade.post
        let depth = descriptor.depthAttachment.texture
        if let depth, let destination = depthCopy.copy {
            blit.copy(sourceTexture: depth, destinationTexture: destination)
        }
        markComputeStep(.postCopy, encoder: blit)
        if depth != nil, let destination = depthCopy.copy {
            argumentTable.setTexture(
                destination.gpuResourceID, index: TextureIndex.sceneDepth.rawValue
            )
            encodeVolumetricLight(blit, post: &post, frameOffset: frameOffset, slot: state.slot)
            encodeScreenEffects(
                blit, post: &post, inputs: (depth: destination, scene: copy), slot: state.slot
            )
        }
        var drawn = grade
        encodeBloomAndScreenBlur(blit, grade: &drawn, scene: copy, slot: state.slot)
        blit.barrier(
            afterStages: [.blit, .dispatch], beforeQueueStages: .fragment,
            visibilityOptions: .device
        )
        blit.endEncoding()
        guard
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: Self.compositeDescriptor(
                    after: descriptor,
                    keepsDepth: upscale.isTemporal
                )
            )
        else { return nil }
        bindScenePassFrameArguments(encoder: encoder, frameOffset: frameOffset)
        encoder.label = "Image Space Composite"
        bindImageSpaceUniforms(drawn, post: post, slot: state.slot)
        argumentTable.setTexture(copy.gpuResourceID, index: TextureIndex.sceneColor.rawValue)
        encoder.setRenderPipelineState(imageSpacePass.pipeline)
        encoder.setCullMode(.none)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        var next = ScenePassState(encoder: encoder, slot: state.slot, frustum: state.frustum)
        next.drawCursor = state.drawCursor
        next.instanceCursor = state.instanceCursor
        next.stats = state.stats
        return next
    }

    /// The effects that read the scene's colour and depth copies.
    private func encodeScreenEffects(
        _ encoder: any MTL4ComputeCommandEncoder,
        post: inout PostEffectUniforms?,
        inputs: (depth: any MTLTexture, scene: any MTLTexture),
        slot: Int
    ) {
        encodeHistoryPasses(encoder, post: &post, inputs: inputs, slot: slot)
        encodeImageFlare(encoder, post: &post, scene: inputs.scene, slot: slot)
        encodeDepthOfField(encoder, post: &post, inputs: inputs, slot: slot)
    }

    private func bindImageSpaceUniforms(
        _ grade: ImageSpaceGrade,
        post override: PostEffectUniforms? = nil,
        slot: Int
    ) {
        var uniforms = grade.uniforms
        let offset = ImageSpacePassResources.uniformStride * slot
        unsafe imageSpacePass.uniformBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<ImageSpaceUniforms>.size)
        argumentTable.setAddress(
            imageSpacePass.uniformBuffer.gpuAddress + UInt64(offset),
            index: BufferIndex.imageSpaceUniforms.rawValue
        )
        argumentTable.setAddress(
            imageSpacePass.luminanceBuffer.gpuAddress
                + UInt64(ImageSpacePassResources.luminanceStride * slot),
            index: BufferIndex.imageSpaceLuminance.rawValue
        )
        var post = override ?? grade.post ?? PostEffectUniforms()
        let postOffset = ImageSpacePassResources.postUniformStride * slot
        unsafe imageSpacePass.postUniformBuffer.contents().advanced(by: postOffset)
            .copyMemory(from: &post, byteCount: MemoryLayout<PostEffectUniforms>.size)
        argumentTable.setAddress(
            imageSpacePass.postUniformBuffer.gpuAddress + UInt64(postOffset),
            index: BufferIndex.postEffectUniforms.rawValue
        )
    }

    /// The same targets, loading the graded color and the stored depth. An upscaled frame
    /// keeps depth and stencil, because the temporal scaler and the hold read them after.
    static func compositeDescriptor(
        after descriptor: MTL4RenderPassDescriptor, keepsDepth: Bool
    ) -> MTL4RenderPassDescriptor {
        let next = MTL4RenderPassDescriptor()
        next.colorAttachments[0].texture = descriptor.colorAttachments[0].texture
        next.colorAttachments[0].loadAction = .load
        next.colorAttachments[0].storeAction = .store
        next.depthAttachment.texture = descriptor.depthAttachment.texture
        next.depthAttachment.loadAction = .load
        next.depthAttachment.storeAction = keepsDepth ? .store : .dontCare
        next.stencilAttachment.texture = descriptor.stencilAttachment.texture
        next.stencilAttachment.loadAction = keepsDepth ? .load : .clear
        next.stencilAttachment.storeAction = keepsDepth ? .store : .dontCare
        next.stencilAttachment.clearStencil = 0
        return next
    }

    /// The full-screen blur counts in quarter-size texels, so it scales with the target.
    static func uniforms(
        _ parameters: ImageSpaceParameters,
        toneMapping: ImageSpaceToneMapping = ImageSpaceToneMapping(),
        motion: ImageSpaceMotion = ImageSpaceMotion()
    ) -> ImageSpaceUniforms {
        let radial = parameters.radialBlur
        let hdr = parameters.hdr
        return ImageSpaceUniforms(
            tint: parameters.tint,
            fade: parameters.fade,
            grading: SIMD4(
                parameters.saturation,
                parameters.brightness,
                parameters.contrast,
                parameters.blurRadius
            ),
            extra: SIMD4(
                lowHalf: SIMD2(parameters.doubleVision, 0),
                highHalf: radial.center
            ),
            toneMapping: SIMD4(0, toneMapping.white, toneMapping.mode, toneMapping.headroom),
            quarterPivot: toneMapping.pivots,
            quarterExposure: toneMapping.exposures,
            radialBlur: SIMD4(radial.strength, radial.rampUp, radial.start, radial.rampDown),
            blur: SIMD4(
                radial.downStart, Float(motion.radialTaps),
                ImageSpaceMotion.radialStep(taps: motion.radialTaps), 0
            ),
            bloom: motion.blooms
                ? SIMD4(
                    ImageSpaceMotion.bloomRadius(hdr.bloomBlurRadius),
                    hdr.bloomThreshold, hdr.bloomScale, hdr.receiveBloomThreshold
                )
                : .zero
        )
    }
}

/// The tone-mapping inputs of one frame. `mode` 0 is off, 1 measures, and 2 also tone maps.
struct ImageSpaceToneMapping {
    var white: Float = 0
    var mode: Float = 0
    /// The adapted luminance X and the exposure of each screen quarter.
    var pivots = SIMD4<Float>(repeating: 0)
    var exposures = SIMD4<Float>(repeating: 1)
    /// The display headroom; 1 keeps the output at most white.
    var headroom: Float = 1
}

/// The luminance counters one frame wrote: a fixed-point sum and a sample count per quarter.
struct MeasuredLuminance {
    let counters: [UInt32]

    var quarters: [Float?] {
        (0 ..< EyeAdaptationQuarters.count).map {
            ToneMappingState.meanLuminance(sum: counters[$0 * 2], count: counters[$0 * 2 + 1])
        }
    }

    /// The mean over the whole frame. The sum is 64-bit: four quarters can pass 32 bits.
    var whole: Float? {
        var sum: UInt64 = 0
        var count: UInt64 = 0
        for quarter in 0 ..< EyeAdaptationQuarters.count {
            sum += UInt64(counters[quarter * 2])
            count += UInt64(counters[quarter * 2 + 1])
        }
        guard count > 0 else { return nil }
        return Float(sum) / Float(count) / ToneMappingState.fixedPointScale
    }
}

/// The per-frame inputs of the grade that the image-space values do not hold.
struct ImageSpaceMotion {
    /// The game's bloom radius: the `IMGS` value cut to a whole number from 1 to 7.
    static func bloomRadius(_ radius: Float) -> Float {
        Float(min(max(Int(radius.isFinite ? radius : 1), 1), 7))
    }

    /// The game's radial blur taps on each side of a pixel for its quality level 0 to 2.
    static func radialTaps(level: Int) -> Int {
        [2, 6, 10][min(max(level, 0), 2)]
    }

    /// The share of the blur's reach between two taps. The last tap lies at the full reach at
    /// every quality level (docs/skyrim/rendering/image-space.md#blur-effects).
    static func radialStep(taps: Int) -> Float {
        1 / Float(max(taps, 1))
    }

    var blooms = false
    var radialTaps = 10
}
