import Foundation

nonisolated public struct WorldLoadTimeline: Equatable, Sendable {
    public enum StageState: Equatable, Sendable {
        case pending
        case running
        case finished(Duration)
    }

    public private(set) var states: [WorldLoadStage: StageState]

    public init() {
        states = Dictionary(uniqueKeysWithValues: WorldLoadStage.allCases.map { ($0, .pending) })
    }

    public mutating func apply(_ event: WorldLoadEvent) {
        switch event.kind {
        case .started:
            states[event.stage] = .running
        case let .finished(duration):
            states[event.stage] = .finished(duration)
        }
    }

    public func state(of stage: WorldLoadStage) -> StageState {
        states[stage] ?? .pending
    }

    public var finishedCount: Int {
        WorldLoadStage.allCases.count { stage in
            guard case .finished = state(of: stage) else { return false }
            return true
        }
    }

    /// From 0 to 1, by finished stage count.
    public var fraction: Double {
        Double(finishedCount) / Double(WorldLoadStage.allCases.count)
    }

    /// From 0 to 1 over the stages that end before the game opens. Each counts by its time in
    /// an earlier load, `seconds`, and one without a time by the average.
    public func dataFraction(weighing seconds: [WorldLoadStage: Double] = [:]) -> Double {
        let stages = WorldLoadStage.allCases.filter { !$0.runsOnMainThread }
        let known = stages.compactMap { seconds[$0] }
        let average = known.isEmpty ? 1 : known.reduce(0, +) / Double(known.count)
        var (done, total) = (0.0, 0.0)
        for stage in stages {
            let weight = seconds[stage] ?? average
            total += weight
            if case .finished = state(of: stage) {
                done += weight
            }
        }
        return total > 0 ? done / total : 0
    }

    /// The time of each finished stage.
    public var seconds: [WorldLoadStage: Double] {
        states.compactMapValues { state in
            guard case let .finished(duration) = state else { return nil }
            return duration / .seconds(1)
        }
    }

    /// The running stages, in list order.
    public var runningStages: [WorldLoadStage] {
        WorldLoadStage.allCases.filter { state(of: $0) == .running }
    }

    /// The finished stages, slowest first.
    public var slowestFirst: [(stage: WorldLoadStage, duration: Duration)] {
        WorldLoadStage.allCases
            .compactMap { stage in
                if case let .finished(duration) = state(of: stage) {
                    (stage, duration)
                } else {
                    nil
                }
            }
            .sorted { $0.duration > $1.duration }
    }
}
