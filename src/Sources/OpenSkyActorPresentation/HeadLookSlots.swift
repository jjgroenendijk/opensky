// The six look slots of one actor and the script look cycle, as pure state
// (docs/skyrim/animation/head-tracking.md#what-an-actor-looks-at).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the running world says about the look of one actor this frame.
nonisolated public struct HeadLookFacts: Equatable, Sendable {
    /// The slots the state of the world fills, such as the combat target.
    public var targets: [HeadLookSlot: ReferenceKey]
    /// `SetHeadTracking(false)`: the actor's head tracking does not run.
    public var isOff: Bool
    public var isInScene: Bool
    public var saysLine: Bool
    /// The third switch of `Game.SetInChargen`.
    public var isInCharGen: Bool
    /// The target of `Actor.SetLookAt` with pathing, which the body follows.
    public var bodyTarget: ReferenceKey?

    public static let none = HeadLookFacts()

    public init(
        targets: [HeadLookSlot: ReferenceKey] = [:], isOff: Bool = false,
        isInScene: Bool = false, saysLine: Bool = false, isInCharGen: Bool = false,
        bodyTarget: ReferenceKey? = nil
    ) {
        self.targets = targets
        self.isOff = isOff
        self.isInScene = isInScene
        self.saysLine = saysLine
        self.isInCharGen = isInCharGen
        self.bodyTarget = bodyTarget
    }
}

nonisolated struct HeadLookSlots: Equatable, Sendable {
    private struct Held: Equatable {
        let target: ReferenceKey
        let until: Float?
    }

    private var held: [HeadLookSlot: Held] = [:]
    /// The filled slots of the last step.
    private(set) var filled: [HeadLookSlot: ReferenceKey] = [:]
    /// Slot 0.
    var fallback: ReferenceKey?
    private(set) var holdUntil: Float = -.infinity
    /// Counts down while the script cycle runs; negative while the actor looks away.
    private(set) var scriptTimer: Float?
    private(set) var isInScene = false

    mutating func set(_ target: ReferenceKey, in slot: HeadLookSlot, until: Float?) {
        held[slot] = Held(target: target, until: until)
    }

    mutating func clear(_ slot: HeadLookSlot) {
        held[slot] = nil
    }

    func target(in slot: HeadLookSlot) -> ReferenceKey? {
        held[slot]?.target ?? filled[slot]
    }

    var highest: HeadLookSlot? {
        filled.keys.max()
    }

    /// A new default target is picked only while no hold runs and at most the script slot
    /// is in use.
    func picksDefault(at clock: Float) -> Bool {
        clock >= holdUntil && Set(held.keys).union(filled.keys).isSubset(of: [.script])
    }

    /// Fills the slots for one frame. A target that went becomes the default target for
    /// `hold` seconds, but not after a fight, nor when a scene begins or ends.
    mutating func fill(
        _ facts: HeadLookFacts, at clock: Float, hold: Float,
        isLoaded: (ReferenceKey) -> Bool
    ) {
        let changesScene = facts.isInScene != isInScene
        isInScene = facts.isInScene
        if facts.targets[.combat] != nil, filled[.combat] == nil {
            held[.exact] = nil
        }
        held = held.filter { slot, entry in
            if changesScene, !facts.isInScene, slot == .script {
                return false
            }
            return entry.until.map { $0 > clock } ?? true && isLoaded(entry.target)
        }
        var next = facts.targets.filter { isLoaded($0.value) }
        if changesScene {
            next[.script] = nil
        }
        next.merge(held.mapValues(\.target)) { _, set in set }
        if !changesScene, hold > 0 {
            for slot in HeadLookSlot.allCases where slot != .combat && next[slot] == nil {
                guard let old = filled[slot], isLoaded(old) else { continue }
                fallback = old
                holdUntil = clock + hold
            }
        }
        filled = next
        if let target = fallback, !isLoaded(target) {
            fallback = nil
        }
        if next[.script] == nil {
            scriptTimer = nil
        }
    }

    /// The target that wins now, after one frame of the script cycle.
    mutating func choose(
        _ facts: HeadLookFacts, deltaTime: Float, settings: HeadTrackingSettings
    ) -> ReferenceKey? {
        guard let highest, let target = filled[highest] else { return fallback }
        guard highest == .script else { return target }
        // Away from a scene the timer stands still, and the actor never looks away.
        guard facts.isInScene, !facts.saysLine, !facts.isInCharGen else { return target }
        let looksAway = HeadTrackingCore.stepScriptTimer(
            &scriptTimer, deltaTime: deltaTime, settings: settings
        )
        return looksAway ? fallback ?? target : target
    }
}
