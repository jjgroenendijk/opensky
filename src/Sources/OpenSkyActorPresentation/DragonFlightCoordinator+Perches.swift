// How a dragon's Sit package records its perch, and the entry of a dragon that starts on it.

import OpenSkyWorldInterface

extension DragonFlightCoordinator {
    /// The sit step records its perch on every pass, so the landing tree reads it
    /// (docs/skyrim/world/dragon-flight.md#landings).
    func recordPerch(
        _ candidate: DragonFlightCandidate, perches: [DragonPerch], world: any DragonFlightWorld
    ) {
        var perch: DragonPerch?
        if case let .perch(furniture)? = candidate.packageFlight {
            perch = perches.first { $0.reference == furniture }
        }
        guard recordedPerches[candidate.key] != perch?.reference else { return }
        recordedPerches[candidate.key] = perch?.reference
        world.recordPerch(candidate.key, on: perch)
    }

    /// A flyer whose 3D has just been attached, not in the air, with a Sit package on a
    /// loaded perch takes the instant entry and starts on the perch
    /// (docs/skyrim/world/furniture-instant-entry.md).
    func enterPerchInstantly(
        _ candidate: DragonFlightCandidate, perches: [DragonPerch], world: any DragonFlightWorld
    ) {
        guard
            !candidate.isDead, flights[candidate.key] == nil,
            case let .perch(furniture)? = candidate.packageFlight,
            let perch = perches.first(where: { $0.reference == furniture }),
            world.enterPerchInstantly(candidate.key, on: perch),
            world.holdForFlight(candidate.key) != nil
        else { return }
        var state = DragonFlightState(feet: perch.feet, yaw: perch.yaw, phase: .perched)
        state.perch = perch
        flights[candidate.key] = state
        let inputs = DragonFlightGraphNames.inputs(state, settings: settings)
        world.moveFlying(candidate.key, state: state, inputs: inputs)
    }
}
