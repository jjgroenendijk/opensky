// How an actor gets off its seat: its exit clip carries it out, and it stands where the clip ends.
// See docs/skyrim/world/furniture.md#getting-up.

import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension FurnitureCoordinator {
    /// Moves each leaving actor along its exit clip, and ends each exit whose clip is done.
    func carryLeavers() {
        guard let world else { return }
        for (actor, occupancy) in exits {
            let seat = occupancy.seat.seat
            let isFree = givesControlsBack(actor)
            // Until the exit plays, the motion is still that of the seat idle.
            if world.furnitureExitIsLoading(actor), !isFree {
                world.moveFurnitureActor(actor, to: seat.seatedPose)
                continue
            }
            guard let sample = world.furnitureMotion(of: actor) else {
                // The idle may end before this step sees its last frame.
                let end = exitEnds[actor] ?? seat.standingPose(entry: occupancy.entry)
                finishExit(of: actor, at: end)
                continue
            }
            let pose = seat.leavingPose(sample)
            if sample.isFinished || isFree {
                finishExit(of: actor, at: pose)
            } else {
                let last = FurnitureMotionSample(sample.track, elapsed: sample.track.seconds)
                exitEnds[actor] = seat.leavingPose(last)
                world.moveFurnitureActor(actor, to: pose)
            }
        }
    }

    private func finishExit(of actor: ReferenceKey, at pose: FurniturePose) {
        exits[actor] = nil
        exitEnds[actor] = nil
        world?.finishStanding(actor, at: pose)
    }
}
