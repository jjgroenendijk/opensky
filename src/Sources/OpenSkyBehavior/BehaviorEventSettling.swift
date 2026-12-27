// The passes that end an update: the events the walk raised move the machines at once, before
// the game can send its next event. Each pass walks the tree with no time going by.
// Rules: docs/skyrim/animation/behavior-runtime.md#the-order-of-events.

import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance.UpdateStep {
    /// The passes one update makes at most. Events left after them are lost.
    static var mostPasses: Int {
        5
    }

    /// Handles the events of `first`, and those they raise in turn. When no node waits for the
    /// rest, they need no walk.
    func settling(_ first: BehaviorUpdateResult) -> BehaviorUpdateResult {
        var result = first
        owner.nodeMemory.isSettling = true
        defer { owner.nodeMemory.isSettling = false }
        for _ in 0 ..< Self.mostPasses {
            guard owner.isWaitedEventPending() else {
                return result.hearing(owner.takePendingEvents())
            }
            result = result.followed(by: pass(step: 0))
        }
        owner.takePendingEvents()
        return result
    }
}

nonisolated extension BehaviorUpdateResult {
    /// The pose of `later`, with this result's travel and the events of both.
    fileprivate func followed(by later: Self) -> Self {
        var result = Self(
            bones: later.bones, rootMotion: rootMotion, firedEvents: firedEvents,
            unboundEvents: unboundEvents + later.unboundEvents,
            unmatchedAnnotations: unmatchedAnnotations + later.unmatchedAnnotations
        )
        result.unset = later.unset
        return result.hearing(later.firedEvents)
    }

    /// Each event with the same payload is heard once an update.
    fileprivate func hearing(_ events: [BehaviorEvent]) -> Self {
        let new = events.filter { !firedEvents.contains($0) }
        guard !new.isEmpty else { return self }
        var result = Self(
            bones: bones, rootMotion: rootMotion, firedEvents: firedEvents + new,
            unboundEvents: unboundEvents, unmatchedAnnotations: unmatchedAnnotations
        )
        result.unset = unset
        return result
    }
}

nonisolated extension BehaviorGraphInstance {
    /// Whether a node waits for an event that is queued for the next pass.
    private func isWaitedEventPending() -> Bool {
        let names = pendingEventNames()
        guard !names.isEmpty else { return false }
        childGraphs.refreshVariables()
        return names.contains {
            isEventTaken($0) || isEventListenedFor($0)
                || !globalWildcards().routes(on: $0).isEmpty
        }
    }

    /// Empties the queues of this graph and the running graphs below it. Returns the events
    /// of this one.
    @discardableResult
    private func takePendingEvents() -> [BehaviorEvent] {
        for child in referencedGraphs.values where child?.isActive == true {
            child?.takePendingEvents()
        }
        pulledEventNames = [:]
        noteEventsSeen(events.beginUpdate(isSettling: true))
        return events.endUpdate()
    }

    /// Whether a node other than a state machine reacts to the event.
    private func isEventListenedFor(_ name: String) -> Bool {
        if
            let id = events.index(of: name),
            reachedThisUpdate.contains(where: {
                !isSilenced($0) && object(at: $0)?.listens(for: id) == true
            })
        {
            return true
        }
        return referencedGraphs.values.contains {
            $0?.hearsEvents == true && $0?.isEventListenedFor(name) == true
        }
    }
}

nonisolated extension HKBClass {
    fileprivate func listens(for event: Int) -> Bool {
        switch self {
        case let driven as HKBEventDrivenModifier:
            [driven.activateEventId, driven.deactivateEventId].contains(event)
        case let counter as BSEventEveryNEventsModifier:
            counter.eventToCheckFor.id == event
        case let cyclic as BSCyclicBlendTransitionGenerator:
            [cyclic.eventToCrossBlend.id, cyclic.eventToFreezeBlendValue.id].contains(event)
        case let matching as HKBPoseMatchingGenerator:
            [matching.startPlayingEventId, matching.startMatchingEventId].contains(event)
        default: false
        }
    }
}

nonisolated extension HKBStateMachine {
    /// Whether one of the machine's own four event ids is `event`.
    func movesOnItsOwn(event: Int) -> Bool {
        [
            returnToPreviousStateEventId, randomTransitionEventId,
            transitionToNextHigherStateEventId, transitionToNextLowerStateEventId
        ].contains(event)
    }
}
