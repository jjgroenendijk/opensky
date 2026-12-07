// Drives MetalFX temporal upscaling each frame: jitters the scene projection, writes
// motion vectors, runs the scaler, and copies its output into the frame target before
// the SWF and UI layers draw at full size. See docs/rendering/upscaling.md.

public import Metal
import MetalFX
import OpenSkyFormatsCore
public import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
public import simd

/// The renderer's upscaling state.
public struct UpscaleState {
    let resources: UpscaleResources
    var renderScale = RenderScale.off
    var upscaler = UpscalerKind.temporal
    /// Set when MetalFX refused the last scaler request; cleared by a new choice.
    var creationFailure: String?
    var targets: UpscaleTargets?
    /// The scaler build for the latest request no targets matched.
    var scalerBuild: UpscaleScalerBuild?
    var frame = 0
    /// Why the next frame starts its history over; nil keeps it.
    var pendingReset: UpscaleResetCause? = .targets
    /// History resets since launch, by cause.
    var historyResetCauses: [UpscaleResetCause: Int] = [:]
    var historyResets: Int {
        historyResetCauses.values.reduce(0, +)
    }

    var previousViewProjection: float4x4?
    var previousView: float4x4?
    var previousModels: [MotionKey: float4x4] = [:]
    var previousBonePrepared: Set<ObjectIdentifier> = []
    var motionInstances: any MTLBuffer?
    var motionInstanceCapacity = 0
    /// Off leaves moving objects and wind-moved vertices with camera motion only, so a test
    /// can see those passes work.
    var objectMotionEnabled = true
    /// Set while this frame's temporal path takes motion, so the scene records the wind
    /// draws and the particle draws of the reactive mask.
    var collectsMotionDraws = false
    var windMotionDraws: [WindMotionDraw] = []
    var reactiveDraws: [ReactiveParticleDraw] = []
    var grassMotionDraws: [GrassMotionDraw] = []
    var previousWindClock: WindMotionClock?
    public var interpolation = FrameInterpolationState()

    init(resources: UpscaleResources) {
        self.resources = resources
    }

    var unavailableReason: String? {
        if let creationFailure {
            return creationFailure
        }
        return switch upscaler {
        case .temporal: resources.temporalUnavailableReason
        case .spatial: resources.spatialUnavailableReason
        }
    }

    /// The sizes of the last upscaled frame; nil while upscaling is off.
    var sizes: (input: SIMD2<Int>, output: SIMD2<Int>)? {
        targets.map { ($0.inputSize, $0.outputSize) }
    }

    /// True while MetalFX builds the scaler the current settings ask for.
    var isBuildingScaler: Bool {
        renderScale.isOn && scalerBuild.map { $0.scalers == nil } ?? false
    }

    public var status: UpscaleStatus {
        var status = UpscaleStatus(
            inputSize: targets?.inputSize, outputSize: targets?.outputSize,
            upscaler: upscaler, historyResets: historyResets, unavailableReason: unavailableReason,
            buildingScaler: isBuildingScaler
        )
        status.historyResetCauses = historyResetCauses
        return status
    }
}

/// One instance of a moving draw group, so last frame's matrix can be found again.
struct MotionKey: Hashable {
    let mesh: ObjectIdentifier
    let instance: UInt32
}

/// What one upscaled frame needs after the scene pass.
struct UpscaleFrame {
    let targets: UpscaleTargets
    let jitter: SIMD2<Float>
    /// The projection the scene's depth was drawn with, so a pass that rebuilds positions
    /// from that depth lands on the same points.
    let jitteredProjection: float4x4
    let jitteredViewProjection: float4x4
    let viewProjection: float4x4
    let reset: Bool
    /// Where the interpolated frame goes; nil builds none.
    let interpolatedTarget: MTL4RenderPassDescriptor?
}

extension Renderer {
    /// A camera that moves farther than this in one frame cut, so its history is stale.
    static let upscaleCutDistance: Float = 1024
    /// A turn larger than this in one frame is a cut too (cosine of 60 degrees).
    static let upscaleCutCosine: Float = 0.5

    public var renderScale: RenderScale {
        get { upscale.renderScale }
        set {
            guard newValue != upscale.renderScale else { return }
            upscale.renderScale = newValue
            upscale.creationFailure = nil
            upscale.pendingReset = .settings
        }
    }

    public var upscaler: UpscalerKind {
        get { upscale.upscaler }
        set {
            guard newValue != upscale.upscaler else { return }
            upscale.upscaler = newValue
            upscale.creationFailure = nil
            upscale.pendingReset = .settings
        }
    }

    /// Drops the upscaler's history, so the next frame shows nothing from earlier ones.
    func resetUpscaleHistory() {
        upscale.pendingReset = .requested
    }

    /// Prepares this frame's targets and jitter; nil draws at full size.
    func beginUpscaleFrame(
        target: MTL4RenderPassDescriptor,
        interpolatedTarget: MTL4RenderPassDescriptor?,
        projection: float4x4,
        view: float4x4
    ) -> UpscaleFrame? {
        upscale.interpolation.lastFrameInterpolated = false
        upscale.collectsMotionDraws = false
        upscale.windMotionDraws.removeAll(keepingCapacity: true)
        upscale.grassMotionDraws.removeAll(keepingCapacity: true)
        upscale.reactiveDraws.removeAll(keepingCapacity: true)
        guard
            upscale.renderScale.isOn, upscale.unavailableReason == nil,
            let color = target.colorAttachments[0].texture,
            let targets = upscaleTargets(output: SIMD2(color.width, color.height), color: color)
        else {
            releaseUpscaleTargets()
            return nil
        }
        // The spatial scaler has no history to fill, so it gets the plain projection.
        upscale.collectsMotionDraws = targets.motion != nil
        let jitter = targets.kind == .temporal ? RenderScale.jitter(frame: upscale.frame) : .zero
        upscale.frame += 1
        let jittered = RenderScale.jittered(projection, by: jitter, inputSize: targets.inputSize)
        let cause = upscale.pendingReset ?? (isCameraCut(view: view) ? .cameraCut : nil)
        if let cause {
            upscale.historyResetCauses[cause, default: 0] += 1
        }
        let reset = cause != nil
        return UpscaleFrame(
            targets: targets,
            jitter: jitter,
            jitteredProjection: jittered,
            jitteredViewProjection: jittered * view,
            viewProjection: projection * view,
            reset: reset,
            interpolatedTarget: targets.interpolation == nil ? nil : interpolatedTarget
        )
    }

    /// The scene pass targets at the input size, cleared like the frame target.
    func upscaleSceneDescriptor(
        _ frame: UpscaleFrame,
        matching target: MTL4RenderPassDescriptor
    ) -> MTL4RenderPassDescriptor {
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = frame.targets.color
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].clearColor = target.colorAttachments[0].clearColor
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.depthAttachment.texture = frame.targets.depth
        descriptor.depthAttachment.loadAction = .clear
        descriptor.depthAttachment.clearDepth = target.depthAttachment.clearDepth
        descriptor.depthAttachment.storeAction = .store
        descriptor.stencilAttachment.texture = frame.targets.depth
        descriptor.stencilAttachment.loadAction = .clear
        // The thin-feature hold reads the held-out bit.
        descriptor.stencilAttachment.storeAction = .store
        return descriptor
    }

    /// Ends the scene encoder, writes motion, upscales, and opens a full-size encoder on
    /// `target` with the upscaled frame drawn. Nil when an encoder cannot be made.
    func encodeUpscale(
        _ frame: UpscaleFrame,
        into output: (target: MTL4RenderPassDescriptor, sceneDepth: any MTLTexture),
        state: ScenePassState,
        frameOffset: Int
    ) -> ScenePassState? {
        let (target, sceneDepth) = output
        var shown = frame.targets.output
        switch frame.targets.scaler {
        case let .temporal(scaler):
            state.encoder.endEncoding()
            markScenePassSegment(next: .reactiveMask)
            guard encodeReactiveMask(frame, sceneDepth: sceneDepth) else { return nil }
            markScenePassSegment(next: .upscale)
            let uniforms = writeMotionUniforms(frame, slot: state.slot)
            guard
                encodeCameraMotion(frame, sceneDepth: sceneDepth, uniforms: uniforms),
                encodeObjectMotion(frame, sceneDepth: sceneDepth, state: state, uniforms: uniforms),
                encodeWindMotion(frame, sceneDepth: sceneDepth, state: state, uniforms: uniforms)
            else { return nil }
            encodeScaler(scaler, frame: frame, sceneDepth: sceneDepth)
            guard let held = encodeThinFeatureHold(
                frame,
                sceneDepth: sceneDepth,
                uniforms: uniforms
            ) else { return nil }
            shown = held
            guard
                encodeInterpolatedFrame(
                    frame, sceneDepth: sceneDepth, state: state, frameOffset: frameOffset
                )
            else { return nil }
        case let .spatial(scaler):
            state.encoder.barrier(
                afterStages: .fragment, beforeQueueStages: Self.upscaleStages,
                visibilityOptions: .device
            )
            state.encoder.endEncoding()
            markScenePassSegment(next: .upscale)
            scaler.colorTexture = frame.targets.color
            scaler.outputTexture = frame.targets.output
            scaler.inputContentWidth = frame.targets.inputSize.x
            scaler.inputContentHeight = frame.targets.inputSize.y
            scaler.encode(commandBuffer: commandBuffer)
        }
        markScenePassSegment(next: .overlays)
        guard
            let encoder = commandBuffer.makeRenderCommandEncoder(
                descriptor: Self.upscaleCompositeDescriptor(target)
            )
        else { return nil }
        encoder.label = "Upscale Composite"
        encodeComposite(shown, encoder: encoder, frameOffset: frameOffset)
        finishUpscaleFrame(frame)
        var next = ScenePassState(encoder: encoder, slot: state.slot, frustum: state.frustum)
        next.drawCursor = state.drawCursor
        next.instanceCursor = state.instanceCursor
        next.stats = state.stats
        return next
    }

    /// Every stage the scaler's own encoders may use.
    static let upscaleStages: MTLStages = [.vertex, .fragment, .dispatch, .blit, .machineLearning]

    private func encodeScaler(
        _ scaler: any MTL4FXTemporalScaler, frame: UpscaleFrame, sceneDepth: any MTLTexture
    ) {
        let input = frame.targets.inputSize
        scaler.colorTexture = frame.targets.color
        scaler.depthTexture = sceneDepth
        scaler.motionTexture = frame.targets.motion
        scaler.reactiveMaskTexture = frame.targets.reactive
        scaler.outputTexture = frame.targets.output
        scaler.inputContentWidth = input.x
        scaler.inputContentHeight = input.y
        // Signs checked against native frames: the other choices lose 2 to 8 dB.
        scaler.jitterOffsetX = frame.jitter.x
        scaler.jitterOffsetY = frame.jitter.y
        scaler.motionVectorScaleX = Float(input.x)
        scaler.motionVectorScaleY = Float(input.y)
        scaler.isDepthReversed = false
        scaler.reset = frame.reset
        scaler.encode(commandBuffer: commandBuffer)
    }

    /// Draws `texture`, at the frame size, as the first draw of `encoder`.
    func encodeComposite(
        _ texture: any MTLTexture, encoder: any MTL4RenderCommandEncoder, frameOffset: Int
    ) {
        encoder.barrier(
            afterQueueStages: Self.upscaleStages, beforeStages: .fragment,
            visibilityOptions: .device
        )
        bindScenePassFrameArguments(encoder: encoder, frameOffset: frameOffset)
        argumentTable.setTexture(texture.gpuResourceID, index: TextureIndex.diffuse.rawValue)
        encoder.setRenderPipelineState(upscale.resources.composite)
        encoder.setDepthStencilState(uiResources.depthState)
        encoder.setCullMode(.none)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func finishUpscaleFrame(_ frame: UpscaleFrame) {
        frame.targets.swapInterpolationHistory()
        upscale.previousViewProjection = frame.viewProjection
        upscale.previousView = frameInput.view.viewMatrix()
        upscale.previousBonePrepared = frameBonePrepared
        upscale.previousWindClock = currentWindClock
        upscale.pendingReset = nil
    }

    static func upscaleCompositeDescriptor(
        _ target: MTL4RenderPassDescriptor
    ) -> MTL4RenderPassDescriptor {
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target.colorAttachments[0].texture
        descriptor.colorAttachments[0].loadAction = .dontCare
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.depthAttachment.texture = target.depthAttachment.texture
        descriptor.depthAttachment.loadAction = .clear
        descriptor.depthAttachment.clearDepth = target.depthAttachment.clearDepth
        descriptor.depthAttachment.storeAction = .dontCare
        descriptor.stencilAttachment.texture = target.stencilAttachment.texture
        descriptor.stencilAttachment.loadAction = .clear
        descriptor.stencilAttachment.storeAction = .dontCare
        return descriptor
    }

    private func isCameraCut(view: float4x4) -> Bool {
        guard let previous = upscale.previousView else { return true }
        let now = view.inverse
        let before = previous.inverse
        let moved = simd_distance(now.columns.3, before.columns.3)
        let turned = simd_dot(
            simd_normalize(SIMD3(now.columns.2.x, now.columns.2.y, now.columns.2.z)),
            simd_normalize(SIMD3(before.columns.2.x, before.columns.2.y, before.columns.2.z))
        )
        return moved > Self.upscaleCutDistance || turned < Self.upscaleCutCosine
    }

    private func upscaleTargets(output: SIMD2<Int>, color: any MTLTexture) -> UpscaleTargets? {
        let request = upscaleScalerRequest(output: output, colorFormat: color.pixelFormat)
        if let targets = upscale.targets, targets.request == request {
            return targets
        }
        releaseUpscaleTargets()
        guard let built = takeBuiltScalers(for: request) else { return nil }
        let sizes = "\(request.input.x) x \(request.input.y) to \(output.x) x \(output.y)"
        if request.interpolates, built.scaler != nil, built.interpolator == nil {
            upscale.interpolation.creationFailure =
                "MetalFX refused a frame interpolator for \(sizes)"
        }
        guard
            let scaler = built.scaler,
            let targets = attempt({
                try UpscaleTargets(
                    request, scaler: scaler, interpolator: built.interpolator,
                    device: pipelineCache.device
                )
            })
        else {
            upscale.creationFailure = "MetalFX refused a \(upscale.upscaler) scaler for \(sizes)"
            return nil
        }
        upscale.targets = targets
        upscale.pendingReset = .targets
        residencySet.addAllocations(targets.allocations)
        residencySet.commit()
        return targets
    }

    private func releaseUpscaleTargets() {
        guard let old = upscale.targets else { return }
        upscale.targets = nil
        upscale.previousViewProjection = nil
        upscale.previousView = nil
        upscale.previousModels = [:]
        upscale.previousWindClock = nil
        retireAllocations(old.allocations)
    }
}
