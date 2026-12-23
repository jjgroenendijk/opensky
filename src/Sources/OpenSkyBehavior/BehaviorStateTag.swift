// `BSiStateTaggingGenerator`: while it runs, the graph reports one `iState` value, such as
// `MT_Drunk_iStateGen` in `mt_behavior.hkx`. The tag with the highest priority wins, and the
// newest of two equal ones (docs/skyrim/animation/actor-state-graph.md).

import Foundation
import OpenSkyFormatsAnimation

/// One `iState` value a running state tagging generator publishes.
nonisolated public struct BehaviorStateTag: Equatable, Sendable {
    public let value: Int32
    public let priority: Int
    /// The place of the generator's start among all tag starts of the character.
    public let start: Int

    public init(value: Int32, priority: Int, start: Int = 0) {
        self.value = value
        self.priority = priority
        self.start = start
    }

    /// Whether this tag wins over `other`: by priority, then as the newer one.
    func outranks(_ other: BehaviorStateTag) -> Bool {
        (priority, start) > (other.priority, other.start)
    }
}

/// Numbers the starts of the tagging generators. A graph shares it with the graphs it
/// references, because one character has one order of starts.
nonisolated final class BehaviorStateTagClock {
    private var last = 0

    func next() -> Int {
        last += 1
        return last
    }
}

/// The tagging generators of one graph.
nonisolated struct BehaviorStateTagMemory {
    var clock = BehaviorStateTagClock()
    /// When each generator the last update reached started.
    private(set) var starts: [HKXPointerTarget: Int] = [:]
    private var startsThisUpdate: [HKXPointerTarget: Int] = [:]
    /// Whether any tag ever ran.
    var hasTagged = false

    mutating func beginUpdate() {
        startsThisUpdate = [:]
    }

    mutating func endUpdate() {
        starts = startsThisUpdate
    }

    mutating func forgetStarts() {
        starts = [:]
        startsThisUpdate = [:]
    }

    /// The start of the generator at `target`, new when the last update did not reach it.
    mutating func start(of target: HKXPointerTarget) -> Int {
        let start = startsThisUpdate[target] ?? starts[target] ?? clock.next()
        startsThisUpdate[target] = start
        return start
    }
}

nonisolated extension BehaviorGraphInstance {
    /// Keeps `tag` when it outranks the tag chosen so far.
    func noteStateTag(_ tag: BehaviorStateTag) {
        if let current = stateTagThisUpdate, !tag.outranks(current) {
            return
        }
        stateTagThisUpdate = tag
    }

    /// Notes the tag of `tagging`, with its bound values when the graph binds them.
    func noteStateTag(of tagging: BSiStateTaggingGenerator, _ visit: BehaviorVisit) {
        noteStateTag(BehaviorStateTag(
            value: Int32(
                truncatingIfNeeded: visit.bound.int("iStateToSetAs", or: tagging.stateToSetAs)
            ),
            priority: visit.bound.int("iPriority", or: tagging.priority),
            start: nodeMemory.stateTags.start(of: visit.target)
        ))
    }

    /// True when the last update's tag holds the value of the constant `name`, such as
    /// `iState_NPCDrunk`.
    public func isTaggingState(_ name: String) -> Bool {
        guard let tag = stateTag, let constant = variable(named: name) else { return false }
        return tag.value == Int32(truncatingIfNeeded: constant.intValue)
    }

    /// Writes the last update's tag to the state variable `name`. Before the first tag the
    /// variable keeps its start value, and with no tag left it is 0.
    public func writeTaggedState(to name: String) {
        nodeMemory.stateTags.hasTagged = nodeMemory.stateTags.hasTagged || stateTag != nil
        guard nodeMemory.stateTags.hasTagged else { return }
        let value = BehaviorVariableValue.int(stateTag?.value ?? 0)
        guard let current = variable(named: name), current != value else { return }
        setVariable(value, named: name)
    }
}
