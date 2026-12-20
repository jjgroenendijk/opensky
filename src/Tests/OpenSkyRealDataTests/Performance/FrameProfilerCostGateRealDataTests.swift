// The frame profiler's cost while it records, measured on optimised code
// (docs/opensky/tools/frame-profiler.md#cost).

import OpenSkyFormatsCore
import OpenSkyTagsTesting
import Testing

private final class DiscardingSink: FrameProfileSink {
    func write(_: FrameProfileBatch) {}
    func finish() {}
}

@Suite(.tags(.perf))
@MainActor
struct FrameProfilerCostGateRealDataTests {
    /// 2% of a 60 fps frame. A frame of the opening cart ride times about 100 stages.
    private static let budgetMicroseconds = 1e6 / 60 * 0.02

    @Test(.enabled(if: RealDataEnvironment.canTimeCode))
    func aRecordedFrameOfAHundredStagesCostsUnderTwoPercentOfAFrame() {
        let profiler = FrameProfiler()
        let names = (0 ..< 10).map { "stage\($0)" }
        profiler.start(DiscardingSink())
        let frames = 5000
        let elapsed = ContinuousClock().measure {
            for number in 0 ..< frames {
                profiler.beginFrame(number: number)
                for outer in names {
                    profiler.measure(outer) {
                        for inner in names.prefix(9) {
                            profiler.measure(inner) {}
                        }
                    }
                }
                profiler.endFrame(gpuMS: 1)
            }
        }
        profiler.stop()
        let perFrame = elapsed / .microseconds(1) / Double(frames)
        #expect(perFrame < Self.budgetMicroseconds, "\(perFrame) µs per frame")
    }
}
