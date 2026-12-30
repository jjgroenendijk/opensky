// GPU time per pass, from Metal 4 timestamp counter heaps. Each mark ends the pass
// before it. Apple GPUs run one render encoder's draws together per tile, so the
// marks sit between encoders only (docs/opensky/tools/benchmark.md).

public import Metal
import OpenSkyFormatsCore
import OpenSkyRenderResources

/// The passes in frame order. A pass that a frame skips takes no time.
nonisolated public enum GPUPass: String, CaseIterable, Codable, Sendable {
    /// Texture streaming and the ray-traced shadow build.
    case setup
    case shadows
    /// The main pass up to the scene depth copy: sky, opaque geometry, and grass.
    case opaque
    /// The snow subsurface pass, with the scene copies it reads.
    case snowSubsurface
    /// The motion vectors, when an effect reads them before the scaler does.
    case motion
    /// The rest of the world: decals, water, blended geometry, refraction, and particles.
    case world
    /// The split image-space pass copies the scene colour and depth.
    case postCopy
    /// The volumetric light grid.
    case volumetricLight
    /// The normals and the depth pyramid the occlusion and indirect light traces read.
    case postSurface
    /// The ambient occlusion trace.
    case ambientOcclusion
    case ambientOcclusionBlur
    /// The screen-space indirect light trace.
    case indirectLight
    case indirectLightBlur
    /// The screen-space reflection of lit surfaces.
    case reflection
    /// The volumetric light read at each pixel's depth and blended with last frame.
    case volumetricLightApply
    case volumetricLightBlur
    /// The image-based lens flare.
    case imageFlare
    /// The quarter-size blurred copy the depth of field mixes in.
    case depthOfField
    /// The quarter-size bloom.
    case bloom
    /// The quarter-size copy the full-screen blur shows.
    case screenBlur
    /// The image space composite, when it needs its own encoder.
    case imageSpace
    /// The temporal scaler's reactive mask: the held-out surfaces and the particles.
    case reactiveMask
    /// Motion vectors, the scaler, the thin-feature hold, and the interpolated frame.
    case upscale
    /// What draws after the last split: screen blood, the HUD, and the UI.
    case overlays
}

public final class GPUPassTimer {
    /// The frame start plus one mark per pass, with room for a repeated mark.
    static let entriesPerSlot = GPUPass.allCases.count * 2 + 1
    /// Resolved frames kept for `take`: ten seconds at 60 frames per second.
    static let heldFrames = 600

    private let heaps: [any MTL4CounterHeap]
    private let ticksPerMS: Double
    /// The marks written into each slot's heap, in order, and the frame they belong to.
    private var marks: [[GPUPass]]
    private var slotFrames: [Int?]
    private var slot = 0
    private var completed: [[GPUPass: Double]] = []
    /// The pass the open main-pass encoder is timed as.
    private var openSegment = GPUPass.opaque
    /// Gets each frame's pass times as they resolve, beside the ones `take` returns.
    public var onResolve: (([GPUPass: Double]) -> Void)?

    public init?(device: any MTLDevice, slots: Int) {
        let descriptor = MTL4CounterHeapDescriptor()
        descriptor.type = .timestamp
        descriptor.count = Self.entriesPerSlot
        var heaps: [any MTL4CounterHeap] = []
        for _ in 0 ..< slots {
            guard let heap = attempt({ try device.makeCounterHeap(descriptor: descriptor) })
            else { return nil }
            heap.label = "GPU Pass Timer"
            heaps.append(heap)
        }
        let frequency = device.queryTimestampFrequency()
        guard frequency > 0 else { return nil }
        self.heaps = heaps
        ticksPerMS = Double(frequency) / 1000
        marks = Array(repeating: [], count: slots)
        slotFrames = Array(repeating: nil, count: slots)
    }

    /// Reads the slot's last frame once `completedFrame` says the GPU finished it, then
    /// writes this frame's start mark.
    func beginFrame(
        slot: Int, frame: Int, completedFrame: Int, commandBuffer: any MTL4CommandBuffer
    ) {
        self.slot = slot
        if let previous = slotFrames[slot], previous <= completedFrame {
            resolve(slot: slot)
        }
        heaps[slot].invalidateCounterRange(0 ..< Self.entriesPerSlot)
        marks[slot] = []
        slotFrames[slot] = frame
        commandBuffer.writeTimestamp(counterHeap: heaps[slot], index: 0)
    }

    /// Ends `pass` between two encoders.
    func mark(_ pass: GPUPass, commandBuffer: any MTL4CommandBuffer) {
        guard let index = nextIndex(for: pass) else { return }
        commandBuffer.writeTimestamp(counterHeap: heaps[slot], index: index)
    }

    /// Ends `pass` inside a compute encoder, once the work before it finished.
    func mark(_ pass: GPUPass, encoder: any MTL4ComputeCommandEncoder) {
        guard let index = nextIndex(for: pass) else { return }
        encoder.writeTimestamp(granularity: .precise, counterHeap: heaps[slot], index: index)
    }

    /// The main pass starts as `opaque`; each split names the encoder after it.
    func beginMainPass() {
        openSegment = .opaque
    }

    /// Ends the open main-pass segment at an encoder boundary and names the next one.
    func markSegment(next: GPUPass, commandBuffer: any MTL4CommandBuffer) {
        mark(openSegment, commandBuffer: commandBuffer)
        openSegment = next
    }

    /// Ends the last main-pass segment after its encoder.
    func endMainPass(commandBuffer: any MTL4CommandBuffer) {
        mark(openSegment, commandBuffer: commandBuffer)
    }

    /// Per-pass milliseconds of each frame the GPU finished since the last call.
    public func take() -> [[GPUPass: Double]] {
        defer { completed = [] }
        return completed
    }

    private func nextIndex(for pass: GPUPass) -> Int? {
        guard slotFrames[slot] != nil, marks[slot].count + 1 < Self.entriesPerSlot else {
            return nil
        }
        marks[slot].append(pass)
        return marks[slot].count
    }

    private func resolve(slot: Int) {
        let count = marks[slot].count + 1
        defer { slotFrames[slot] = nil }
        guard
            count > 1,
            let data = attempt({ try heaps[slot].resolveCounterRange(0 ..< count) }),
            data.count >= count * MemoryLayout<UInt64>.stride
        else { return }
        let ticks = unsafe data
            .withUnsafeBytes { unsafe Array($0.bindMemory(to: UInt64.self).prefix(count)) }
        var frame: [GPUPass: Double] = [:]
        // A counter the GPU never wrote reads zero, so a pair with one is skipped.
        for (index, pass) in marks[slot].enumerated()
            where ticks[index] != 0 && ticks[index + 1] >= ticks[index]
        {
            frame[pass, default: 0] += Double(ticks[index + 1] - ticks[index]) / ticksPerMS
        }
        // Nothing takes them while only the frame profiler listens.
        if completed.count >= Self.heldFrames {
            completed.removeFirst()
        }
        completed.append(frame)
        onResolve?(frame)
    }
}

extension Renderer {
    /// Ends the open main-pass segment at an encoder boundary and names the next one.
    func markScenePassSegment(next: GPUPass) {
        passTimer?.markSegment(next: next, commandBuffer: commandBuffer)
    }

    /// Ends a step of the image-space compute encoder.
    func markComputeStep(_ pass: GPUPass, encoder: any MTL4ComputeCommandEncoder) {
        passTimer?.mark(pass, encoder: encoder)
    }

    /// Starts or stops pass timing; the first frames after a start have no samples yet.
    public func setPassTimingEnabled(_ enabled: Bool) {
        passTimer = enabled ? passTimer ?? GPUPassTimer(
            device: device, slots: GPUFactory.maxFramesInFlight
        ) : nil
    }
}
