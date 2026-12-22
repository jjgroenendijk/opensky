// The `XAPR` delay: the CK wiki "Reference" page gives it as "the number of seconds to
// wait after the parent's activation before activating this reference".

public import OpenSkyFormatsESM
import OpenSkyScriptingInterface

/// One activate child waiting for its parent's delay to run out.
nonisolated public struct DelayedActivation: Equatable, Sendable {
    public let child: ReferenceKey
    public let parent: ReferenceKey
    public var remaining: Float
}

extension PapyrusWorldStateBridge.ActivationDelays {
    /// Counts the delays down by `seconds` and activates each child whose delay ran out,
    /// with its parent as the activator. Returns the `OnActivate` events queued.
    @discardableResult
    public func advanceDelayedActivations(by seconds: Float) -> Int {
        guard
            !bridge.runState.delayedActivations.isEmpty, seconds.isFinite,
            seconds > 0 else { return 0 }
        for index in bridge.runState.delayedActivations.indices {
            bridge.runState.delayedActivations[index].remaining -= seconds
        }
        let due = bridge.runState.delayedActivations.filter { $0.remaining <= 0 }
        bridge.runState.delayedActivations.removeAll { $0.remaining <= 0 }
        let activations = bridge.activations
        return due.reduce(0) { queued, pending in
            guard !activations.refusesUse(pending.child, by: pending.parent) else { return queued }
            return queued + bridge.activate(
                pending.child, by: pending.parent,
                togglesOpen: activations.opens(pending.child, by: pending.parent)
            ).queuedEvents
        }
    }
}
