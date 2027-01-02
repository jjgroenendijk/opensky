// The session start reports its renderer and game systems steps to the launcher as they
// start and end; the first frame is not a launcher step.

import Foundation
@testable import OpenSkyLoading
import OpenSkyWorldInterface
import Testing

@MainActor
struct SessionStartRecorderTests {
    @Test func reportsEachLauncherStepAroundItsWork() {
        let recorder = SessionStartRecorder(wallClock: { Date(timeIntervalSince1970: 0) })
        var events: [WorldLoadEvent] = []
        recorder.report = { events.append($0) }

        let value = recorder.measure(.systems) {
            #expect(events == [WorldLoadEvent(stage: .gameSystems, kind: .started)])
            return 7
        }

        #expect(value == 7)
        #expect(events.count == 2)
        guard case .finished = events.last?.kind else {
            Issue.record("no finished event")
            return
        }
        #expect(events.last?.stage == .gameSystems)
        #expect(recorder.timing.measured.map(\.phase) == [.systems])
    }

    @Test func theFirstFrameIsNotALauncherStep() {
        let recorder = SessionStartRecorder(wallClock: { Date(timeIntervalSince1970: 0) })
        var events: [WorldLoadEvent] = []
        recorder.report = { events.append($0) }
        recorder.measure(.firstFrame) {}
        #expect(events.isEmpty)
    }

    @Test func aStartWaitsUntilTheFirstFrameDrew() {
        let recorder = SessionStartRecorder(wallClock: { Date(timeIntervalSince1970: 0) })
        #expect(!recorder.awaitsFirstFrame)
        recorder.waitForFirstFrame()
        #expect(recorder.awaitsFirstFrame)
        recorder.frameDidDraw()
        #expect(!recorder.awaitsFirstFrame)
    }
}
