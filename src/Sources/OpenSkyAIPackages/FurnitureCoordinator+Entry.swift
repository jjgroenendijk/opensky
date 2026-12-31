// How an actor gets onto its seat: the entry it takes, and its way from where it stands to the
// seated pose. See docs/skyrim/world/furniture.md#arriving-at-the-seat.

import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// The way of one actor onto its seat.
nonisolated struct FurnitureApproach: Equatable {
    /// Where the entry clip starts.
    let start: FurniturePose
    /// The motion of that clip, once it plays.
    var track: ClipTrack?
}

extension FurnitureCoordinator {
    /// The entry chosen when the actor's path to `seat` was made.
    public func planEntry(
        _ entry: FurnitureEntry, into seat: PackageSeat, for actor: ReferenceKey
    ) {
        plannedEntries[actor] = (seat, entry)
    }

    /// Starts the way onto the seat the actor took. Without a planned entry it chooses one,
    /// and tries again in the next frame while the motion of an entry clip loads.
    func startEntry(of actor: ReferenceKey, planned: FurnitureEntry? = nil) {
        guard let world, let seat = occupancies[actor]?.seat else { return }
        let choice = planned.map(FurnitureEntryChoice.chosen)
            ?? world.furnitureEntry(into: seat, for: actor)
        undecided.insert(actor)
        var start: FurniturePose?
        switch choice {
        case .loading: return
        case .noIdle: break
        case let .chosen(entry):
            takeSide(entry.side, actor: actor)
            if entry.hasMotion {
                // The player is put on the entry point. An NPC's clip starts where it stands.
                start = actor == .player
                    ? entry.pose : world.furnitureActorPose(actor) ?? entry.pose
            }
        }
        undecided.remove(actor)
        approaches[actor] = start.map { FurnitureApproach(start: $0) }
        if actor == .player || start == nil {
            world.moveFurnitureActor(actor, to: start ?? seat.seat.seatedPose)
        }
        if let occupancy = occupancies[actor] {
            world.placeSeated(actor, in: occupancy)
        }
    }

    /// Where the entry has the actor now; nil once it is over.
    func approachPose(
        of actor: ReferenceKey, on seat: FurnitureSeat, sample: FurnitureMotionSample?
    ) -> FurniturePose? {
        guard let approach = approaches[actor] else { return nil }
        guard let sample else {
            // The actor stays where it is until its clip plays.
            if approach.track == nil, world?.furnitureChange(of: actor) != nil {
                return approach.start
            }
            approaches[actor] = nil
            return nil
        }
        guard !sample.isFinished, approach.track == nil || approach.track == sample.track else {
            approaches[actor] = nil
            return nil
        }
        approaches[actor]?.track = sample.track
        return seat.enteringPose(sample, from: approach.start)
    }

    /// Where an actor stands whose entry clip has not begun.
    func unstartedPose(of actor: ReferenceKey) -> FurniturePose? {
        approaches[actor].flatMap { $0.track == nil ? $0.start : nil }
    }
}
