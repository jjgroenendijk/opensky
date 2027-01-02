// A seated player, such as a cart passenger: the graph plays the seat idle and
// nothing moves the body. See docs/skyrim/animation/idle-runtime.md.

import OpenSkyBehavior
import OpenSkyWorldInterface
import simd

nonisolated extension LocomotionBridge {
    /// Plays an idle on the graph, as `PlayIdle` does. A seated step raises it again
    /// until the graph is in `state`; a walking step raises it once. An idle that comes
    /// while the graph still loads waits for it, or a cart's passenger misses its seat.
    public func playIdle(_ name: String, state: String?) {
        pendingIdle = (name, state)
    }

    /// A seated step runs the graph's seat state and nothing else: a seated player
    /// neither walks nor falls, so no variable or edge event goes in. `feet` is where
    /// the seat holds the player, so readers of `status` follow a moving vehicle.
    public func advanceSeated(deltaTime: Float, feet: SIMD3<Float>) {
        updateStatus { status in
            status.feetPosition = feet
            status.lastPlan = .still
            status.verticalVelocity = 0
            status.isGrounded = true
        }
        guard deltaTime > 0 else { return }
        actionAfterStop = nil
        if let graph, let idle = pendingIdle {
            raise(idle.event)
            _ = advanceGraph(deltaTime: deltaTime)
            let entered = idle.state.map { state in
                graph.activeStates.contains { $0.stateName == state }
            }
            pendingIdle = entered ?? true ? nil : idle
        } else {
            _ = advanceGraph(deltaTime: deltaTime)
        }
        footing = ActorFooting()
        wasMoving = false
    }
}
