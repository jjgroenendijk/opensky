// An actor's idle for what the player just did near it, and for a bump.
// See docs/skyrim/scripting/condition-functions-states.md#weight-player-actions-and-bumps.

public import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

extension IdleCoordinator {
    static let reactionSource = "reaction"
    /// A seat's own source, so the seat keeps the actor's place while it reacts.
    static let seatedReactionSource = "furniture reaction"

    /// Plays the idle the reaction picks, if any. The conditions read `moment` only here.
    public func react(to moment: ReactionMomentResolution) {
        guard
            let actor = moment.actor, let store, let now = world?.idleAnimationTime
        else { return }
        let action = moment.action == .bump ? "ActionBumpedInto" : "ActionIdle"
        let selection = selector(for: actor, target: .player) { context in
            context[resolution: ReactionMomentResolution.self] = moment
        }.select(roots: store.roots(underAction: action))
        guard selection.chosen != nil else { return }
        let source = furnitureUses[actor] == nil
            ? Self.reactionSource : Self.seatedReactionSource
        play(selection, on: actor, source: source, now: now)
    }
}
