// The phases of a quest's start and stop, which each take one frame or more.
// See docs/skyrim/quests/start-and-stop.md.

import Foundation
public import OpenSkyConditions

/// How far a start or a stop has come.
nonisolated public enum QuestStartPhase: UInt8, Equatable, Sendable {
    /// No start or stop goes on. The quest is stopped or running.
    case idle = 0
    /// The request waits in the queue. The quest is unchanged.
    case queued = 1
    /// The aliases are filled and the quest is reset. The start-up stages come next.
    case prepared = 2
    /// The start-up stages are set and their fragments run.
    case startUp = 3
    /// `Stop()` cleared the running mark. The shut-down stages have not run.
    case stopRequested = 4
    /// The same for a quest stopped during its start-up.
    case startUpStopped = 5
    /// The shut-down stages are set and their fragments run.
    case shutDown = 6
}

/// The queued start of one quest, and what waits for it.
nonisolated public struct QuestStartState: Equatable, Sendable {
    public var phase: QuestStartPhase
    /// Position in the queue. A lower number starts first.
    public var order: UInt32
    /// Stages that `SetStage` asked for on the stopped quest, in call order.
    public var stages: [UInt16]
    /// The story event that starts the quest. Its scripts hear it at the start-up.
    public var event: StoryEventData?
    /// A start has succeeded before. A "Run Once" quest then refuses a new start.
    public var hasRun: Bool

    public init(
        phase: QuestStartPhase = .idle, order: UInt32 = 0, stages: [UInt16] = [],
        event: StoryEventData? = nil, hasRun: Bool = false
    ) {
        self.phase = phase
        self.order = order
        self.stages = stages
        self.event = event
        self.hasRun = hasRun
    }

    /// True when the save has something to keep beyond the flag bits.
    public var hasRequest: Bool {
        phase != .idle
    }
}

nonisolated extension QuestRuntimeState {
    /// `IsRunning()` as a script and a condition see it: false until the start-up
    /// stage fragments have finished.
    public var reportsRunning: Bool {
        isRunning && start.phase == .idle
    }

    /// `IsStarting()`: the aliases are filled and the quest does not run yet.
    public var isStarting: Bool {
        start.phase == .prepared || start.phase == .startUp
    }

    /// `IsStopped()`: a queued request leaves the quest stopped, and a stop reads as done
    /// until the next quest update.
    public var reportsStopped: Bool {
        !isRunning && [.idle, .queued, .stopRequested].contains(start.phase)
    }

    /// `IsStopping()`.
    public var isStopping: Bool {
        start.phase == .startUpStopped || start.phase == .shutDown
    }

    /// A stop is asked for and has not ended.
    public var awaitsStop: Bool {
        isStopping || start.phase == .stopRequested
    }

    /// The quest starts, runs, or stops, so the story manager leaves it alone.
    public var isBusy: Bool {
        isRunning || isStarting || awaitsStop
    }

    /// Whether an objective call works: not on a stopped quest, nor just after `Stop()`.
    public var takesObjectives: Bool {
        isRunning || isStarting || start.phase == .shutDown
    }

    /// True while a queued start has not reached its start-up stages.
    public var awaitsStart: Bool {
        start.phase == .queued || start.phase == .prepared
    }

    /// This state with a start request at queue position `order`. A quest that
    /// already waits keeps its position.
    public func queueingStart(order: UInt32, stage: UInt16?) -> Self {
        var result = self
        if result.start.phase == .idle {
            result.start.phase = .queued
            result.start.order = order
        }
        if let stage {
            result.start.stages.append(stage)
        }
        return result
    }

    /// This state with the start done: scripts now see a running quest.
    public func finishingStart() -> Self {
        var result = self
        result.start = QuestStartState(hasRun: true)
        return result
    }

    /// This state with the start request dropped, after a required alias did not fill.
    public func cancellingStart() -> Self {
        var result = self
        result.start = QuestStartState(hasRun: start.hasRun)
        return result
    }

    /// This state just after `Stop()`. A quest that neither runs nor starts stays as it is.
    public func requestingStop() -> Self {
        guard isRunning || isStarting else { return self }
        var result = stopping()
        result.start = QuestStartState(
            phase: start.phase == .startUp ? .startUpStopped : .stopRequested,
            hasRun: isRunning || start.hasRun
        )
        return result
    }

    /// This state with the shut-down stages about to run.
    public func shuttingDown() -> Self {
        var result = self
        result.start.phase = .shutDown
        return result
    }

    /// This state with the stop over.
    public func finishingStop() -> Self {
        cancellingStart()
    }

    /// This state with `start` as the save stored it.
    public func restoringStart(_ start: QuestStartState) -> Self {
        var result = self
        result.start = start
        return result
    }
}
