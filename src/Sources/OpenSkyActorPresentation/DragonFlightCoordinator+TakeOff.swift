// A take-off of a dragon with a behaviour graph: the order alone changes nothing, and the
// graph's `FlightTakeOff` starts the flight. See docs/skyrim/world/dragon-landing.md#take-off.

import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension DragonFlightCoordinator {
    /// The graph refuses a take-off during a touchdown and keeps nothing for later, so the
    /// order comes again while the dragon wants to fly.
    func orderTakeOff(_ candidate: DragonFlightCandidate, world: any DragonFlightWorld) {
        let standing = DragonFlightState(feet: candidate.feet, yaw: candidate.yaw)
        let clip = takeOffClip(for: candidate, from: standing, stopsHover: false, world: world)
        orderedTakeOffs.insert(candidate.key)
        world.raiseFlightEvent(clip?.event ?? DragonFlightGraphNames.takeOff, on: candidate.key)
    }

    /// The graph started its take-off clip.
    func leaveGround(_ actor: ReferenceKey, world: any DragonFlightWorld) {
        let seated = flights[actor]
        if seated?.phase == .perched {
            world.leavePerch(actor)
        }
        let standing: DragonFlightState
        if let seated {
            standing = seated
        } else {
            guard
                orderedTakeOffs.remove(actor) != nil, let hold = world.holdForFlight(actor)
            else { return }
            standing = DragonFlightState(feet: hold.feet, yaw: hold.yaw)
            homes[actor] = hold.feet
            _ = world.flightRootTravel(of: actor, collecting: true)
        }
        flights[actor] = DragonFlightRules.enterTakeOffState(standing)
        show(actor, world: world)
    }
}
