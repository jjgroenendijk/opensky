// A dragon whose patrol starts at a Sky Marker is in the air from the start: it cruises with
// no take-off clip. See docs/skyrim/world/dragon-package-flight.md#the-cruise-start.

import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension DragonFlightCoordinator {
    /// A flyer whose 3D has just been attached, with a patrol to a Sky Marker, stands at the
    /// marker with its heading, cruising. Its graph hears of it later.
    func startInTheAir(_ candidate: DragonFlightCandidate, world: any DragonFlightWorld) {
        guard
            flights[candidate.key] == nil,
            case let .skyMarker(marker, _)? = candidate.packageFlight,
            goal(for: candidate).isAirborne, world.holdForFlight(candidate.key) != nil
        else { return }
        flights[candidate.key] = DragonFlightState(
            feet: marker.point, yaw: marker.yaw, phase: .cruising
        )
        dueCruises.insert(candidate.key)
        show(candidate.key, world: world)
    }

    /// A dragon without its graph does not move, and an event it cannot hear would be lost.
    /// Once the graph runs, a due cruise start tells it.
    func holdsStill(_ actor: ReferenceKey, world: any DragonFlightWorld) -> Bool {
        if world.flightGraphIsStarting(actor) {
            return true
        }
        if dueCruises.remove(actor) != nil {
            // The phase is 2 already, so the first passing idle is the cruise.
            let idle = world.takeOffClips(
                for: actor, action: DragonFlightGraphNames.takeOffAction
            ).first
            world.raiseFlightEvent(idle?.event ?? DragonFlightGraphNames.cruiseStart, on: actor)
        }
        return false
    }

    private func show(_ actor: ReferenceKey, world: any DragonFlightWorld) {
        guard let state = flights[actor] else { return }
        let inputs = DragonFlightGraphNames.inputs(state, settings: settings)
        world.moveFlying(actor, state: state, inputs: inputs)
    }
}
