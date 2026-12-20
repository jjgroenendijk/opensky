// Times named stages of each frame while a recording runs, and hands the frames to a
// sink in batches (docs/opensky/tools/frame-profiler.md). Off, each call is one branch.

import Darwin

/// Used on the main thread only, by the frame loop and the code it runs.
public final class FrameProfiler {
    /// Frames per batch: about half a second at 60 frames per second.
    static let batchSize = 30

    private struct StageKey: Hashable {
        let parent: Int32
        let name: String
        let lane: FrameProfileLane
    }

    private struct Open {
        let stage: Int32
        let started: UInt64
    }

    private let clock: () -> UInt64
    public private(set) var sink: (any FrameProfileSink)?
    private var stageIDs: [StageKey: Int32] = [:]
    private var newStages: [FrameProfileStage] = []
    private var totals: [UInt64] = []
    private var calls: [Int32] = []
    private var touched: [Int32] = []
    private var open: [Open] = []
    private var frames: [FrameProfileFrame] = []
    private var recordingStart: UInt64 = 0
    private var frameStart: UInt64?
    private var frameNumber = 0
    private var previousFrameStart: UInt64?

    /// True between `start` and `stop`.
    public private(set) var isRecording = false
    /// Frames handed to the sink since `start`.
    public private(set) var recordedFrames = 0
    /// Distinct stages seen since `start`.
    public var stageCount: Int {
        stageIDs.count
    }

    /// Read once per recorded frame, at its end.
    public var context: (() -> FrameProfileContext)?

    /// `clock` returns nanoseconds; a test passes a fake.
    public init(clock: @escaping () -> UInt64 = FrameProfiler.uptimeNanoseconds) {
        self.clock = clock
    }

    nonisolated public static func uptimeNanoseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    /// Ends any recording first. The first frame is the next `beginFrame`.
    public func start(_ sink: any FrameProfileSink) {
        stop()
        self.sink = sink
        stageIDs = [:]
        newStages = []
        totals = []
        calls = []
        touched = []
        open = []
        frames = []
        recordingStart = clock()
        frameStart = nil
        previousFrameStart = nil
        recordedFrames = 0
        isRecording = true
    }

    /// Writes the frames still held, drops a frame that has not ended, and closes the sink.
    public func stop() {
        guard isRecording, let sink else { return }
        isRecording = false
        flush(to: sink)
        sink.finish()
        self.sink = nil
    }

    public func beginFrame(number: Int) {
        guard isRecording else { return }
        let now = clock()
        frameStart = now
        frameNumber = number
        clearFrame()
    }

    /// `gpuMS` is the GPU time Metal reported during this frame, which belongs to a frame
    /// a few frames back.
    public func endFrame(gpuMS: Double?) {
        guard isRecording, let started = frameStart else { return }
        let now = clock()
        let samples = touched.map { stage in
            FrameProfileSample(
                stage: stage,
                milliseconds: Self.milliseconds(totals[Int(stage)]),
                calls: calls[Int(stage)]
            )
        }
        frames.append(FrameProfileFrame(
            index: recordedFrames,
            renderFrame: frameNumber,
            startMS: Self.milliseconds(started &- recordingStart),
            intervalMS: previousFrameStart.map { Self.milliseconds(started &- $0) },
            cpuMS: Self.milliseconds(now &- started),
            gpuMS: gpuMS,
            context: context?() ?? FrameProfileContext(),
            samples: samples
        ))
        previousFrameStart = started
        frameStart = nil
        clearFrame()
        recordedFrames += 1
        if frames.count >= Self.batchSize, let sink {
            flush(to: sink)
        }
    }

    public func begin(_ name: String) {
        guard isRecording else { return }
        let parent = open.last?.stage ?? -1
        open.append(Open(stage: stage(name, parent: parent, lane: .main), started: clock()))
    }

    public func end() {
        guard isRecording, let last = open.popLast() else { return }
        add(clock() &- last.started, to: last.stage)
    }

    public func measure<T, E>(_ name: String, _ body: () throws(E) -> T) throws(E) -> T {
        guard isRecording else { return try body() }
        begin(name)
        defer { end() }
        return try body()
    }

    /// Adds GPU time of a pass to the frame, under one `gpu` root stage.
    public func addGPU(_ name: String, milliseconds: Double) {
        guard isRecording, milliseconds >= 0 else { return }
        let root = stage("gpu", parent: -1, lane: .gpu)
        add(UInt64((milliseconds * 1e6).rounded()), to: stage(name, parent: root, lane: .gpu))
    }

    private func stage(_ name: String, parent: Int32, lane: FrameProfileLane) -> Int32 {
        let key = StageKey(parent: parent, name: name, lane: lane)
        if let id = stageIDs[key] {
            return id
        }
        let id = Int32(stageIDs.count)
        stageIDs[key] = id
        newStages.append(FrameProfileStage(
            id: id, parent: parent < 0 ? nil : parent, name: name, lane: lane
        ))
        totals.append(0)
        calls.append(0)
        return id
    }

    private func add(_ nanoseconds: UInt64, to stage: Int32) {
        let index = Int(stage)
        if calls[index] == 0 {
            touched.append(stage)
        }
        totals[index] &+= nanoseconds
        calls[index] += 1
    }

    private func clearFrame() {
        for stage in touched {
            totals[Int(stage)] = 0
            calls[Int(stage)] = 0
        }
        touched.removeAll(keepingCapacity: true)
    }

    private func flush(to sink: any FrameProfileSink) {
        guard !frames.isEmpty || !newStages.isEmpty else { return }
        sink.write(FrameProfileBatch(stages: newStages, frames: frames))
        newStages = []
        frames.removeAll(keepingCapacity: true)
    }

    private static func milliseconds(_ nanoseconds: UInt64) -> Double {
        Double(nanoseconds) / 1e6
    }
}

extension FrameProfiler? {
    /// Runs `body` as a stage when a profiler is set.
    public func measure<T, E>(_ name: String, _ body: () throws(E) -> T) throws(E) -> T {
        guard let profiler = self else { return try body() }
        return try profiler.measure(name, body)
    }
}
