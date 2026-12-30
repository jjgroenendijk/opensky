// The time limits on getting on or off a piece of furniture.
// See docs/skyrim/world/furniture.md#stuck-on-the-way-on-or-off.

import OpenSkyConditions
import OpenSkyFormatsESM

/// How long an actor has been on its way on or off its furniture.
nonisolated struct FurnitureChangeTime: Equatable {
    /// After this an NPC is taken off at once.
    static let actorLimit: Float = 15
    /// After this the player's controls come back.
    static let playerLimit: Float = 3

    var state: FurnitureUse.SitState
    var seconds: Float = 0
}

extension FurnitureCoordinator {
    /// Counts the time of each change from its start, and ends an NPC's that takes too long.
    func endStuckChanges(by delta: Float) {
        guard let world else { return }
        let users = Set(occupancies.keys).union(exits.keys)
        for actor in changes.keys where !users.contains(actor) {
            changes[actor] = nil
        }
        for actor in users.sorted() {
            guard let state = world.furnitureChange(of: actor) else {
                changes[actor] = nil
                continue
            }
            var change = changes[actor] ?? FurnitureChangeTime(state: state)
            if change.state != state {
                change = FurnitureChangeTime(state: state)
            }
            change.seconds += delta
            changes[actor] = change
            if actor != .player, change.seconds >= FurnitureChangeTime.actorLimit {
                changes[actor] = nil
                world.takeOffFurniture(actor)
            }
        }
    }

    /// Whether the player got up for so long that it may move again, its clip done or not.
    func givesControlsBack(_ actor: ReferenceKey) -> Bool {
        actor == .player && (changes[actor]?.seconds ?? 0) >= FurnitureChangeTime.playerLimit
    }
}
