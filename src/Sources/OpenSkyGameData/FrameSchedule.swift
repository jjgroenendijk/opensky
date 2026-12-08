// The ordered steps of one per-frame hook. The phase enum declares the order,
// so the order of the wiring statements cannot change the simulation, and a
// system registered late still runs in its own slot.

import Foundation
public import OpenSkyFormatsCore

nonisolated private let frameScheduleLog = EngineLogger(
    subsystem: "nl.jjgroenendijk.opensky",
    category: "FrameSchedule"
)

/// One step slot in a frame hook. The raw value is the run order.
public protocol FramePhase: CaseIterable, Hashable, Sendable, RawRepresentable
    where RawValue == Int {}

/// Runs one step per phase, in phase order. Each phase takes one step only, so a
/// second registration is a wiring bug: it is logged as a fault and dropped.
public final class FrameSchedule<Phase: FramePhase, Value> {
    private struct Step {
        let phase: Phase
        /// The stage name a frame profile records it under.
        let name: String
        let run: (Value) -> Void
    }

    private var steps: [Step] = []

    /// Times each step as a stage named after its phase while a recording runs.
    public var profiler: FrameProfiler?

    public init() {}

    public var registeredPhases: [Phase] {
        steps.map(\.phase)
    }

    public var isEmpty: Bool {
        steps.isEmpty
    }

    public func register(_ phase: Phase, _ step: @escaping (Value) -> Void) {
        guard !steps.contains(where: { $0.phase == phase }) else {
            frameScheduleLog
                .fault("frame phase \(phase) registered twice; the second step is dropped")
            return
        }
        let index = steps.firstIndex { $0.phase.rawValue > phase.rawValue } ?? steps.count
        steps.insert(Step(phase: phase, name: "\(phase)", run: step), at: index)
    }

    public func callAsFunction(_ value: Value) {
        guard let profiler, profiler.isRecording else {
            for step in steps {
                step.run(value)
            }
            return
        }
        for step in steps {
            profiler.measure(step.name) { step.run(value) }
        }
    }
}
