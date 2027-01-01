// The time limits on getting on or off a piece of furniture.
// See docs/skyrim/world/furniture.md#stuck-on-the-way-on-or-off.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldInterface

/// How long an actor has been on its way on or off its furniture.
nonisolated struct FurnitureChangeTime: Equatable {
    /// After this an actor is taken off at once.
    static let limit: Float = 15
    /// After this the player is, while its way onto the seat has not begun.
    static let waitingPlayerLimit: Float = 3

    var state: FurnitureUse.SitState
    var seconds: Float = 0

    /// An NPC whose entry the graph refused has no limit.
    static func limit(of state: FurnitureUse.SitState, for actor: ReferenceKey) -> Float? {
        guard state == .loading else { return limit }
        return actor == .player ? waitingPlayerLimit : nil
    }
}

extension FurnitureCoordinator {
    /// Counts the time of each change from its start, and ends one that takes too long.
    func endStuckChanges(by delta: Float) {
        guard let world else { return }
        let users = Set(occupancies.keys).union(exits.keys)
        for actor in changes.keys where !users.contains(actor) {
            changes[actor] = nil
        }
        for actor in users.sorted() {
            guard
                let state = world.furnitureChange(of: actor),
                let limit = FurnitureChangeTime.limit(of: state, for: actor)
            else {
                changes[actor] = nil
                continue
            }
            var change = changes[actor] ?? FurnitureChangeTime(state: state)
            if change.state != state {
                change = FurnitureChangeTime(state: state)
            }
            change.seconds += delta
            changes[actor] = change
            if change.seconds >= limit {
                takeOff(actor)
            }
        }
    }

    /// An actor that got on stays where it is. One that got off is moved by its exit clip.
    private func takeOff(_ actor: ReferenceKey) {
        guard let occupancy = occupancies[actor] ?? exits[actor] else { return }
        let getsOn = occupancies[actor] != nil
        let place = unstartedPose(of: actor) ?? world?.furnitureActorPose(actor)
        world?.takeOffFurniture(actor)
        vacate(actor)
        keep(occupancy.seat, for: actor)
        if !getsOn {
            world?.finishStanding(actor, at: instantExitPose(of: actor, from: occupancy))
        } else if actor == .player, let place {
            world?.finishStanding(actor, at: place)
        }
    }

    /// Where an actor stands whose exit played no clip.
    func instantExitPose(
        of actor: ReferenceKey, from occupancy: FurnitureOccupancy
    ) -> FurniturePose {
        let seat = occupancy.seat.seat
        return world?.furnitureInstantExit(of: actor).map {
            seat.seatedPose.moved(by: $0.rootOffset(at: $0.seconds), turning: 0)
        } ?? seat.standingPose(entry: occupancy.entry)
    }
}
