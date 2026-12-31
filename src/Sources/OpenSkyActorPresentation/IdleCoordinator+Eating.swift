// An actor eats: one food, and the idle that `ActionIdle` picks for that food. The food is
// not taken from the inventory. docs/skyrim/ai/sandbox.md.

import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

extension IdleCoordinator {
    static let eatingSource = "eating"
    /// A seat's own source, so the seat keeps the actor's place while it eats.
    static let seatedEatingSource = "furniture eating"

    /// Asks for the idle of eating one food. The actor keeps its food until an idle plays or
    /// the meal ends, so it can ask again. After the idle played, a new ask does nothing until
    /// `stopEating`.
    public func eat(_ actor: ReferenceKey, food wanted: ResolvedFormID? = nil) -> SandboxMealIdle {
        guard !fedActors.contains(actor) else { return .plays }
        let answer = playMeal(for: actor, food: wanted)
        if answer == .plays {
            fedActors.insert(actor)
        }
        return answer
    }

    private func playMeal(
        for actor: ReferenceKey,
        food wanted: ResolvedFormID?
    ) -> SandboxMealIdle {
        let source = furnitureUses[actor] == nil ? Self.eatingSource : Self.seatedEatingSource
        if sessions[actor]?.playing?.source == source {
            meals[actor] = nil
            return .plays
        }
        // A standing graph refuses the idle of a seated eater, so the entry goes first
        // (docs/skyrim/world/furniture-instant-entry.md).
        guard furnitureUses[actor] == nil || !entryWaitsForGraph(of: actor) else { return .waits }
        guard let store, let food = meals[actor] ?? randomFood(of: wanted) else { return .noFood }
        meals[actor] = food
        guard let now = world?.idleAnimationTime, sessions[actor]?.waiting?.source != source
        else { return .waits }
        let selection = selector(for: actor, target: food.item) { context in
            context[resolution: UsedItemResolution.self] = food
        }.select(roots: store.roots(underAction: "ActionIdle"))
        guard selection.chosen != nil else { return .waits }
        play(selection, on: actor, source: source, now: now)
        guard sessions[actor]?.playing?.source == source else { return .waits }
        meals[actor] = nil
        return .plays
    }

    /// A random entry of the list, nil when it is nothing to eat.
    private func randomFood(of wanted: ResolvedFormID?) -> UsedItemResolution? {
        guard
            let store, case let foods = wanted.map(store.foods(of:)) ?? store.foods,
            !foods.isEmpty
        else { return nil }
        let food = foods[random(foods.count)]
        guard let type = food.recordType, IdleFood.edibleTypes.contains(type) else { return nil }
        return UsedItemResolution(item: food.key, recordType: type)
    }

    /// Ends the idle of a standing eater that starts to move. True when it did.
    func stopsEatingToMove(_ actor: IdleActorPresence) -> Bool {
        guard sessions[actor.key]?.playing?.source == Self.eatingSource else { return false }
        guard !actor.isStill else {
            sessions[actor.key]?.playing?.stoodStill = true
            return false
        }
        guard sessions[actor.key]?.playing?.stoodStill == true else { return false }
        stopEating(actor.key)
        return true
    }

    /// The meal of an actor that left the loaded cells ends, so its idle plays again when the
    /// actor comes back.
    func endDepartedMeals(actors: [ReferenceKey: IdleActorPresence]) {
        for actor in fedActors where actors[actor] == nil && actor != .player {
            stopEating(actor)
            sessions[actor] = nil
        }
    }

    /// Ends the idle of a standing eater. A seat's exit replaces the idle of a seated one.
    public func stopEating(_ actor: ReferenceKey) {
        meals[actor] = nil
        fedActors.remove(actor)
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
