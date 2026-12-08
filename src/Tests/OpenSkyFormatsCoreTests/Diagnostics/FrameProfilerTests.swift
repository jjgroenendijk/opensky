// The frame profiler over a fake clock: nesting, repeated stages, batches, and off.

import OpenSkyFormatsCore
import OpenSkyTagsTesting
import Synchronization
import Testing

private final class FakeClock {
    var now: UInt64 = 0

    func advance(milliseconds: Double) {
        now += UInt64(milliseconds * 1e6)
    }
}

private final class CollectingSink: FrameProfileSink {
    let batches = Mutex<[FrameProfileBatch]>([])
    let finished = Mutex(false)

    func write(_ batch: FrameProfileBatch) {
        batches.withLock { $0.append(batch) }
    }

    func finish() {
        finished.withLock { $0 = true }
    }

    var all: [FrameProfileBatch] {
        batches.withLock { $0 }
    }
}

@Suite(.tags(.parser))
@MainActor
struct FrameProfilerTests {
    private let clock = FakeClock()
    private let profiler: FrameProfiler

    init() {
        let clock = clock
        profiler = FrameProfiler { clock.now }
    }

    @Test func nestedStagesRecordUnderTheirParent() throws {
        let sink = CollectingSink()
        profiler.start(sink)
        profiler.beginFrame(number: 7)
        profiler.measure("simulation") {
            clock.advance(milliseconds: 1)
            profiler.measure("physics") { clock.advance(milliseconds: 2) }
            profiler.measure("physics") { clock.advance(milliseconds: 3) }
        }
        profiler.endFrame(gpuMS: 4)
        profiler.stop()

        let batch = try #require(sink.all.first)
        #expect(sink.finished.withLock { $0 })
        #expect(batch.stages == [
            FrameProfileStage(id: 0, parent: nil, name: "simulation", lane: .main),
            FrameProfileStage(id: 1, parent: 0, name: "physics", lane: .main)
        ])
        let frame = try #require(batch.frames.first)
        #expect(frame.index == 0)
        #expect(frame.renderFrame == 7)
        #expect(frame.cpuMS == 6)
        #expect(frame.gpuMS == 4)
        #expect(frame.intervalMS == nil)
        #expect(frame.samples.contains(FrameProfileSample(stage: 1, milliseconds: 5, calls: 2)))
        #expect(frame.samples.contains(FrameProfileSample(stage: 0, milliseconds: 6, calls: 1)))
    }

    @Test func framesGoOutInBatchesWithOnlyNewStages() {
        let sink = CollectingSink()
        profiler.start(sink)
        for number in 0 ..< 31 {
            profiler.beginFrame(number: number)
            profiler.measure("audio") { clock.advance(milliseconds: 1) }
            clock.advance(milliseconds: 15)
            profiler.endFrame(gpuMS: nil)
        }
        #expect(sink.all.count == 1)
        profiler.stop()
        let batches = sink.all
        #expect(batches.map(\.frames.count) == [30, 1])
        #expect(batches.map(\.stages.count) == [1, 0])
        #expect(batches[1].frames[0].intervalMS == 16)
        #expect(profiler.recordedFrames == 31)
    }

    @Test func gpuPassesHangUnderOneRoot() throws {
        let sink = CollectingSink()
        profiler.start(sink)
        profiler.beginFrame(number: 0)
        profiler.addGPU("opaque", milliseconds: 2.5)
        profiler.endFrame(gpuMS: nil)
        profiler.stop()
        let batch = try #require(sink.all.first)
        #expect(batch.stages.map(\.lane) == [.gpu, .gpu])
        #expect(batch.stages[1].parent == batch.stages[0].id)
        #expect(batch.frames[0].samples.first { $0.stage == 1 }?.milliseconds == 2.5)
    }

    @Test func offRecordsNothingAndRunsTheBody() {
        var ran = false
        profiler.beginFrame(number: 0)
        profiler.measure("simulation") { ran = true }
        profiler.endFrame(gpuMS: nil)
        #expect(ran)
        #expect(!profiler.isRecording)
        #expect(profiler.stageCount == 0)
    }

    @Test func contextIsReadAtTheFrameEnd() throws {
        let sink = CollectingSink()
        profiler.context = { FrameProfileContext(cell: "Helgen", quest: "MQ101", questStage: 10) }
        profiler.start(sink)
        profiler.beginFrame(number: 0)
        profiler.endFrame(gpuMS: nil)
        profiler.stop()
        let frame = try #require(sink.all.first?.frames.first)
        #expect(frame.context.quest == "MQ101")
        #expect(frame.context.questStage == 10)
    }
}
