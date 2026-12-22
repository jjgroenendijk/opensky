// An actor eats: one random food, and the idle that `ActionIdle` picks for that food. The
// food is not taken from the inventory. docs/skyrim/ai/sandbox.md.

import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData

extension IdleCoordinator {
    static let eatingSource = "eating"
    /// A seat's own source, so the seat keeps the actor's place while it eats.
    static let seatedEatingSource = "furniture eating"

    /// Plays the idle of eating one random food. False when the game names no food; an idle
    /// that does not play still counts as eating.
    public func eat(_ actor: ReferenceKey) -> Bool {
        guard let store, !store.foods.isEmpty else { return false }
        let food = store.foods[random(store.foods.count)]
        guard let now = world?.idleAnimationTime else { return true }
        let selection = selector(for: actor, target: food) { context in
            context[resolution: UsedItemResolution.self] = UsedItemResolution(
                item: food, type: UsedItemResolution.food
            )
        }.select(roots: store.roots(underAction: "ActionIdle"))
        guard selection.chosen != nil else { return true }
        let source = furnitureUses[actor] == nil ? Self.eatingSource : Self.seatedEatingSource
        play(selection, on: actor, source: source, now: now)
        return true
    }

    /// Ends the idle of a standing eater. A seat's exit replaces the idle of a seated one.
    public func stopEating(_ actor: ReferenceKey) {
        guard let session = sessions[actor] else { return }
        if session.waiting?.source == Self.eatingSource {
            sessions[actor]?.waiting = nil
        }
        if session.playing?.source == Self.eatingSource {
            endIdle(of: actor)
            sessions[actor]?.playing = nil
        }
    }
}
