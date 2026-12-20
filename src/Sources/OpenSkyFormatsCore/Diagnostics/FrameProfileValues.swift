// The values a frame profile recording holds: stages, per-frame samples, and the game
// context of each frame (docs/opensky/tools/frame-profiler.md).

/// Where a stage's time was spent.
nonisolated public enum FrameProfileLane: String, Equatable, Sendable {
    /// CPU time on the main thread, measured around the stage.
    case main
    /// GPU time of a render pass, from the pass timer.
    case gpu
}

/// One node of the stage tree. A stage that runs inside another has it as `parent`.
nonisolated public struct FrameProfileStage: Equatable, Sendable {
    public let id: Int32
    public let parent: Int32?
    public let name: String
    public let lane: FrameProfileLane

    public init(id: Int32, parent: Int32?, name: String, lane: FrameProfileLane) {
        self.id = id
        self.parent = parent
        self.name = name
        self.lane = lane
    }
}

/// The time one stage took in one frame, over all its runs in that frame.
nonisolated public struct FrameProfileSample: Equatable, Sendable {
    public let stage: Int32
    public let milliseconds: Double
    public let calls: Int32

    public init(stage: Int32, milliseconds: Double, calls: Int32) {
        self.stage = stage
        self.milliseconds = milliseconds
        self.calls = calls
    }
}

/// What the game was doing in a frame, so a slow frame can be tied to a moment.
nonisolated public struct FrameProfileContext: Equatable, Sendable {
    /// Game days passed, as `GameDaysPassed` counts them.
    public var gameDays: Double?
    public var worldspace: String?
    /// The interior cell's name, or the exterior grid as `x,y`.
    public var cell: String?
    public var position: SIMD3<Float>?
    /// The running main quest's editor ID and its newest stage.
    public var quest: String?
    public var questStage: Int?

    public init(
        gameDays: Double? = nil,
        worldspace: String? = nil,
        cell: String? = nil,
        position: SIMD3<Float>? = nil,
        quest: String? = nil,
        questStage: Int? = nil
    ) {
        self.gameDays = gameDays
        self.worldspace = worldspace
        self.cell = cell
        self.position = position
        self.quest = quest
        self.questStage = questStage
    }
}

/// One recorded frame.
nonisolated public struct FrameProfileFrame: Equatable, Sendable {
    /// The frame's place in the recording, from 0.
    public let index: Int
    /// The renderer's frame number.
    public let renderFrame: Int
    /// Milliseconds from the start of the recording to the start of this frame.
    public let startMS: Double
    /// Milliseconds from the previous frame's start; nil on the first frame.
    public let intervalMS: Double?
    /// Main-thread milliseconds from the frame's start to its end.
    public let cpuMS: Double
    /// GPU milliseconds that Metal reported while this frame ran; nil when none arrived.
    public let gpuMS: Double?
    public let context: FrameProfileContext
    public let samples: [FrameProfileSample]

    public init(
        index: Int,
        renderFrame: Int,
        startMS: Double,
        intervalMS: Double?,
        cpuMS: Double,
        gpuMS: Double?,
        context: FrameProfileContext,
        samples: [FrameProfileSample]
    ) {
        self.index = index
        self.renderFrame = renderFrame
        self.startMS = startMS
        self.intervalMS = intervalMS
        self.cpuMS = cpuMS
        self.gpuMS = gpuMS
        self.context = context
        self.samples = samples
    }
}

/// Frames and the stages first seen since the batch before.
nonisolated public struct FrameProfileBatch: Equatable, Sendable {
    public let stages: [FrameProfileStage]
    public let frames: [FrameProfileFrame]

    public init(stages: [FrameProfileStage], frames: [FrameProfileFrame]) {
        self.stages = stages
        self.frames = frames
    }
}

/// Stores the batches away from the main thread.
nonisolated public protocol FrameProfileSink: AnyObject, Sendable {
    /// Must return at once; the sink does the writing on its own thread.
    func write(_ batch: FrameProfileBatch)
    /// The last call. The sink closes its file once every batch is written.
    func finish()
}
