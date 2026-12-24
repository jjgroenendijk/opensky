// MTKView delegate loop. Scene-pass encoding lives in RendererScenePass;
// setup + resource lifetime live in Renderer and RendererSetup.

public import MetalKit
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import QuartzCore

extension Renderer: MTKViewDelegate {
    public func mtkView(_: MTKView, drawableSizeWillChange size: CGSize) {
        guard size.height > 0 else { return }
        drawableAspectRatio = Float(size.width) / Float(size.height)
        effects.bookModel.screenHeight = Int(size.height)
        rebuildProjection()
    }

    /// Camera, the per-frame hook (streaming may set a scene before this frame encodes),
    /// game clock, world simulation, weather, then audio.
    private func advanceLiveFrame() {
        wallClock.beginFrame()
        let input = profiler.measure("simulation") { frameDriver?.prepareLiveFrame() }
        profiler.measure("adoptFrameInput") { adoptFrameInput(input ?? frameInput) }
        let particleDelta = profiler.measure("animation") { updateAnimationsFromWallClock() }
        profiler.measure("particles") {
            updateParticles(deltaTime: particleDelta)
            advanceReferenceFades(deltaTime: particleDelta)
            advanceLoadingCoverParticlesFromWallClock()
            advanceWorldMapCloudClock()
            updatePrecipitation(deltaTime: particleDelta)
        }
        profiler.measure("audio") { frameDriver?.finishLiveFrame() }
        profiler.measure("purgeResources") { purgeRetiredResources() }
    }

    public func draw(in view: MTKView) {
        if !drawsToWindow, !wallClock.skipsDrawing {
            advanceMinimisedFrame(view: view)
            return
        }
        guard let metalLayer = view.layer as? CAMetalLayer else { return }
        if wallClock.skipsDrawing {
            advanceUndrawnFrames()
            return
        }
        updateDisplayHeadroom(view: view, layer: metalLayer)

        let cpuStart = frameStats.beginFrame()
        profiler.beginFrame(number: frameIndex)
        let frameStart = CACurrentMediaTime()
        profiler.measure("pacing") { paceLiveFrame(view: view, now: frameStart) }
        advanceLiveFrame()

        // Taken after the simulation: a drawable still on screen frees up meanwhile.
        let drawableWait = CACurrentMediaTime()
        let drawable = profiler.measure("drawableWait") { view.currentDrawable }
        upscale.interpolation.drawableWait += CACurrentMediaTime() - drawableWait
        guard
            let drawable, let passDescriptor = view.currentMTL4RenderPassDescriptor,
            profiler.measure("frameSlotWait", { frameSlotIsFree() })
        else {
            frameStats.endFrame(cpuStartNS: cpuStart)
            profiler.endFrame(gpuMS: frameStats.lastGPUMS)
            return
        }

        let slot = frameIndex % GPUFactory.maxFramesInFlight
        beginFrameCapture()
        let allocator = commandAllocators[slot]
        allocator.reset()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        passTimer?.beginFrame(
            slot: slot, frame: frameIndex, completedFrame: Int(endFrameEvent.signaledValue),
            commandBuffer: commandBuffer
        )
        profiler.measure("encodeSetup") { encodeFrameSetup(target: passDescriptor, slot: slot) }
        passTimer?.mark(.setup, commandBuffer: commandBuffer)
        let interpolated = interpolatedDrawable(layer: metalLayer, matching: passDescriptor)

        let (shadowEncoded, encoded) = encodeLivePasses(
            slot: slot, allocator: allocator, descriptor: passDescriptor,
            interpolatedTarget: interpolated?.descriptor
        )
        guard encoded else {
            commandBuffer.endCommandBuffer()
            finishFailedFrame(afterEarlyCommit: shadowEncoded)
            profiler.endFrame(gpuMS: nil)
            return
        }

        encodeWindowCapture(of: drawable.texture)
        commandBuffer.useResidencySet(metalLayer.residencySet)
        commandBuffer.endCommandBuffer()

        profiler.measure("commit") { commitLiveFrame(drawable, interpolated: interpolated) }
        endFrameCapture()
        profiler.measure("present") {
            present(drawable, interpolated: interpolated, view: view, frameStart: frameStart)
        }
        frameStats.endFrame(cpuStartNS: cpuStart)
        profiler.endFrame(gpuMS: frameStats.lastGPUMS)
    }

    /// Undrawn frames hold the main actor this long per display frame, so agent requests and
    /// finished loads still run between batches.
    static let undrawnBatchSeconds = 0.05

    /// Runs whole live frames, simulation and renderer steps alike, but encodes nothing and asks
    /// for no drawable.
    private func advanceUndrawnFrames() {
        let start = CACurrentMediaTime()
        repeat {
            advanceLiveFrame()
        } while wallClock.skipsDrawing && CACurrentMediaTime() - start < Self.undrawnBatchSeconds
    }

    /// The frame rate while the window is minimised. The game's rules keep their clock, and
    /// the GPU does no work. The next drawn frame sets the live rate again.
    static let minimisedFramesPerSecond = 20

    private func advanceMinimisedFrame(view: MTKView) {
        if view.preferredFramesPerSecond != Self.minimisedFramesPerSecond {
            view.preferredFramesPerSecond = Self.minimisedFramesPerSecond
        }
        advanceLiveFrame()
    }

    /// The shadow and scene passes of a live frame: whether the shadow pass encoded, and
    /// whether both did.
    private func encodeLivePasses(
        slot: Int,
        allocator: any MTL4CommandAllocator,
        descriptor: MTL4RenderPassDescriptor,
        interpolatedTarget: MTL4RenderPassDescriptor?
    ) -> (shadows: Bool, scene: Bool) {
        let encodeStart = DispatchTime.now().uptimeNanoseconds
        let shadowEncoded = profiler.measure("encodeShadows") {
            encodeShadowPass(slot: slot, projection: projectionMatrix)
        }
        passTimer?.mark(.shadows, commandBuffer: commandBuffer)
        if shadowEncoded {
            commitEarlyFrameWork(allocator: allocator)
        }
        let encoded = shadowEncoded && profiler.measure("encodeScene") {
            encodeScenePass(
                descriptor: descriptor, slot: slot, projection: projectionMatrix,
                interpolatedTarget: interpolatedTarget
            )
        }
        lastEncodeMS = Double(DispatchTime.now().uptimeNanoseconds - encodeStart) / 1e6
        passTimer?.endMainPass(commandBuffer: commandBuffer)
        return (shadowEncoded, encoded)
    }

    /// The slot's allocator and ring slices are free only once its last frame finished.
    /// Encoding into them earlier makes the GPU read memory the CPU rewrites, so a frame
    /// whose slot is still busy is skipped.
    /// Long enough for any real frame; a GPU that takes longer has stalled.
    static let frameSlotPatienceMS: UInt64 = 1000

    private func frameSlotIsFree() -> Bool {
        let free = endFrameEvent.wait(
            untilSignaledValue: UInt64(frameIndex - GPUFactory.maxFramesInFlight),
            timeoutMS: waitsForFrameSlot ? Self.frameSlotPatienceMS : 10
        )
        if !free {
            skippedFrames += 1
            gpuFrameLog?.recordSkippedFrame()
        }
        return free
    }

    private func commitLiveFrame(
        _ drawable: any CAMetalDrawable,
        interpolated: InterpolatedDrawable?
    ) {
        commandQueue.waitForDrawable(drawable)
        if let interpolated {
            commandQueue.waitForDrawable(interpolated.drawable)
        }
        commitFrame()
        commandQueue.signalDrawable(drawable)
        if let interpolated {
            commandQueue.signalDrawable(interpolated.drawable)
        }
        commandQueue.signalEvent(endFrameEvent, value: UInt64(frameIndex))
        frameIndex += 1
    }
}

extension Renderer {
    /// The work every frame encodes before the shadow and scene passes, live and offscreen.
    func encodeFrameSetup(target: MTL4RenderPassDescriptor, slot: Int) {
        refreshFrameDrawGroups()
        encodeTextureStreaming(target: target)
        encodeRayTracedShadows()
        encodeBookPages(slot: slot)
        prepareSWFFrames(target: target, slot: slot)
    }
}
