// `state load`: the steps from Play to the game window that the launcher lists, with
// each step's time, and the session start phases. Pure.

import Foundation
public import OpenSkyAgentControl
public import OpenSkyWorldInterface

nonisolated public enum AgentLoadReadout {
    /// The data load's stages come from the load report; the session start's steps come
    /// from its own timing, because they run after the report is taken.
    public static func state(report: WorldLoadReport?, session: SessionStartTiming) -> AgentJSON {
        let steps: [AgentJSON] = WorldLoadStage.allCases.map { stage in
            [
                "stage": .string(stage.rawValue), "title": .string(stage.title),
                "mainThread": .bool(stage.runsOnMainThread),
                "ms": milliseconds(duration(of: stage, report: report, session: session))
            ]
        }
        let phases = session.measured.map { phase, duration -> AgentJSON in
            ["phase": .string(phase.rawValue), "ms": milliseconds(duration)]
        }
        return [
            "dataLoadMS": milliseconds(report?.total),
            "sessionStartMS": milliseconds(session.measured.isEmpty ? nil : session.total),
            "steps": .array(steps),
            "sessionPhases": .array(phases)
        ]
    }

    private static func duration(
        of stage: WorldLoadStage, report: WorldLoadReport?, session: SessionStartTiming
    ) -> Duration? {
        switch stage {
        case .renderer: return session.durations[.renderer]
        case .gameSystems: return session.durations[.systems]
        default:
            guard case let .finished(duration) = report?.timeline.state(of: stage) else {
                return nil
            }
            return duration
        }
    }

    private static func milliseconds(_ duration: Duration?) -> AgentJSON {
        guard let duration else { return .null }
        return .number(duration / .milliseconds(1))
    }
}
