// Which walkers are off the ground this frame, for the actor splash rule
// (docs/engine/walk-mode.md).

public import OpenSkyFormatsESM
import OpenSkyPlayer

extension NPCMovementRuntime {
    public func airborneActors() -> Set<ReferenceKey> {
        Set(movers.filter { !$0.value.controller.isGrounded }.keys)
    }
}
