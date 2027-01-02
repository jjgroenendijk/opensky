// The idle records pick the graph event of a movement action, from the facts of the step that
// performs it (docs/skyrim/animation/locomotion-graph.md).

import OpenSkyActorsInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkySessionInterface
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface

extension IdlePort {
    /// Nil refuses the action. A session with no idle records takes the plain events.
    public func locomotionEvent(
        _ action: LocomotionAction, for actor: ReferenceKey, facts: LocomotionActionFacts
    ) -> String? {
        guard store != nil else { return facts.plainEvent(for: action) }
        return actionEvent(action.rawValue, for: actor) { context in
            context.actors = context.actors.replacing(actor) { state in
                state.isSwimming = facts.isSwimming
                state.isSneaking = facts.isSneaking
                state.isSprinting = facts.isSprinting
            }
            if let motion = facts.motion {
                context.motion = context.motion.replacing(actor, with: motion)
            }
        }
    }
}
