// `state load` lists every launcher step in order: the data load stages from the load
// report, and the renderer and game systems steps from the session start timing.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyWorldInterface
import Testing

struct AgentLoadReadoutTests {
    @Test func listsTheDataStagesAndTheSessionStartSteps() throws {
        var timeline = WorldLoadTimeline()
        timeline.apply(WorldLoadEvent(stage: .archives, kind: .finished(.milliseconds(250))))
        var session = SessionStartTiming()
        session.record(.renderer, .milliseconds(500))
        session.record(.systems, .seconds(8))
        session.record(.firstFrame, .milliseconds(100))

        let state = AgentLoadReadout.state(
            report: WorldLoadReport(timeline: timeline, total: .seconds(6)), session: session
        )

        let steps = try #require(state["steps"]?.arrayValue)
        #expect(steps.count == WorldLoadStage.allCases.count)
        #expect(steps.first?["stage"] == "archives")
        #expect(steps.first?["ms"] == 250)
        #expect(steps.first?["mainThread"] == false)
        let systems = try #require(steps.first { $0["stage"] == "gameSystems" })
        #expect(systems["ms"] == 8000)
        #expect(systems["mainThread"] == true)
        #expect(steps.first { $0["stage"] == "worldSession" }?["ms"] == .null)
        #expect(state["dataLoadMS"] == 6000)
        #expect(state["sessionStartMS"] == 8600)
        #expect(state["sessionPhases"]?.arrayValue?.count == 3)
    }

    @Test func aGameWithNoLoadReportHasNullTimes() {
        let state = AgentLoadReadout.state(report: nil, session: SessionStartTiming())
        #expect(state["dataLoadMS"] == .null)
        #expect(state["sessionStartMS"] == .null)
    }
}
