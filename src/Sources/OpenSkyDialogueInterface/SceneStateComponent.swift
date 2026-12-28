// A playing scene as a world-state component, keyed by the SCEN record's
// `ReferenceKey`. A stopped scene has no component: "not playing" is the
// baseline. See docs/skyrim/dialogue/scenes.md.

import Foundation
public import OpenSkyWorldState

/// Where a playing scene stands. Most steps take one frame each
/// (docs/skyrim/dialogue/scenes.md#phases). The raw values go into saves.
nonisolated public enum SceneStage: UInt8, Sendable {
    /// Marked as playing; it holds nobody yet.
    case waiting = 0
    /// Holds its actors and sent its begin fragment.
    case held = 1
    /// Tests the start conditions of the phase, or the repeat flag after the last one.
    case conditions = 2
    /// Sent the phase's begin fragment.
    case entering = 3
    /// The begin fragment returned. The actions start in the next frame.
    case entered = 4
    case running = 5
    /// Sent the phase's end fragment.
    case leaving = 6
    /// Sent the scene's end fragment. The next frame stops it.
    case ending = 7
}

/// Why a scene is paused: one mark per kind of event, not one per actor. A pause by
/// death has no mark.
nonisolated public struct ScenePauseReasons: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let combat = Self(rawValue: 0x01)
    public static let dialogue = Self(rawValue: 0x02)
    public static let observingCombat = Self(rawValue: 0x04)
    public static let walkingToPartner = Self(rawValue: 0x08)
}

nonisolated public struct SceneRuntimeState: WorldStateComponent, Sendable {
    /// The phase the scene is in, 0-based.
    public var phase: UInt32
    public var stage: SceneStage
    /// Actions, by index in the SCEN action list, that started and have not ended.
    public private(set) var running: [SceneActionProgress]
    /// Actions that ended in the current scene run.
    public private(set) var completed: [UInt32]
    /// Scene seconds when an actor's behaviour flags paused the scene. Nil: not paused.
    public var pausedAt: Double?
    public var pauses: ScenePauseReasons = []
    /// Scene seconds when a conversation scene passed its last phase and began its
    /// walk-away wait. Not saved: a load starts the 2 s again.
    public var walkAwayAt: Double?
    /// Started by `ForceStart()`, so it does not wait for its actors. Not saved.
    public var isForced = false
    /// Scene seconds at the save, which a load moves the start times by.
    public var savedAt: Double?
    /// The done actions of a loaded save whose actors do not have their package back yet.
    /// Not saved: every load fills it.
    public private(set) var unheld: [UInt32] = []

    public static var componentKind: WorldStateComponentKind {
        .scene
    }

    /// Without `stage`, as in a save from before stages, the other fields tell it.
    public init(
        phase: UInt32 = 0,
        phaseEntered: Bool = false,
        running: [SceneActionProgress] = [],
        completed: [UInt32] = [],
        pausedAt: Double? = nil,
        stage: SceneStage? = nil
    ) {
        self.phase = phase
        self.running = running.sorted { $0.action < $1.action }
        self.completed = Array(Set(completed)).sorted()
        self.pausedAt = pausedAt
        let begun = phase > 0 || !running.isEmpty || !completed.isEmpty
        self.stage = stage ?? (phaseEntered ? .running : begun ? .conditions : .waiting)
    }

    /// The phase passed its start conditions.
    public var phaseEntered: Bool {
        switch stage {
        case .entering, .entered, .running, .leaving: true
        case .waiting, .held, .conditions, .ending: false
        }
    }

    /// A scene that waits before its begin fragment holds nobody.
    public var holdsActors: Bool {
        stage != .waiting
    }

    public func isRunning(_ action: UInt32) -> Bool {
        running.contains { $0.action == action }
    }

    /// Adds a started action, or replaces its progress.
    public mutating func run(_ progress: SceneActionProgress) {
        running.removeAll { $0.action == progress.action }
        running.append(progress)
        running.sort { $0.action < $1.action }
    }

    public mutating func complete(_ action: UInt32) {
        running.removeAll { $0.action == action }
        guard !completed.contains(action) else { return }
        completed.append(action)
        completed.sort()
    }

    /// A done action starts again.
    public mutating func reopen(_ action: UInt32) {
        completed.removeAll { $0 == action }
    }

    /// The actor of a done action has its package again, or never will.
    public mutating func hold(_ action: UInt32) {
        unheld.removeAll { $0 == action }
    }

    /// Takes out an action that a later phase cut off.
    public mutating func cut(_ action: UInt32) {
        running.removeAll { $0.action == action }
    }

    /// The state as a load hands it on: every stored time moves from the clock of the save to
    /// the clock of this session, and the actors of done actions wait for their packages.
    /// A save with no clock counts from its latest time.
    public func rebased(to now: Double) -> Self {
        var state = self
        state.unheld = completed
        let times = running.map(\.startedAt) + [pausedAt, walkAwayAt].compactMap(\.self)
        guard let origin = savedAt ?? times.max() else { return state }
        let shift = now - origin
        state.running = running.map { $0.shifted(by: shift) }
        state.pausedAt = pausedAt.map { $0 + shift }
        state.walkAwayAt = walkAwayAt.map { $0 + shift }
        state.savedAt = nil
        return state
    }
}

/// One started action: when it started and how long it lasts. A start time, not
/// an elapsed time, so a running scene writes the store only when it changes.
nonisolated public struct SceneActionProgress: Equatable, Sendable {
    public let action: UInt32
    /// Scene seconds at the start.
    public let startedAt: Double
    /// Seconds after which it completes. Nil: it waits for its phase to end.
    public let duration: Float?
    /// The timer's time is up; the action is done in the next frame. Not saved.
    public var isUp = false

    public init(action: UInt32, startedAt: Double, duration: Float?) {
        self.action = action
        self.startedAt = startedAt
        self.duration = duration
    }

    public func isDone(at now: Double) -> Bool {
        guard let duration else { return false }
        return now - startedAt >= Double(duration)
    }

    public func shifted(by seconds: Double) -> Self {
        var moved = Self(action: action, startedAt: startedAt + seconds, duration: duration)
        moved.isUp = isUp
        return moved
    }
}

nonisolated extension WorldStateComponentKind {
    /// A playing scene. Keyed by the SCEN base record, which is in no cell.
    public static let scene = Self(rawValue: "scene", order: 22, affectsCellBuild: false)
}
