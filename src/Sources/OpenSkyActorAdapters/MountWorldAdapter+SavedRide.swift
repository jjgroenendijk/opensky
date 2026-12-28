// The player's ride of a loaded save, which waits until the mount and both graphs can take it
// (docs/skyrim/world/riding.md#saving-and-loading).

import OpenSkyFormatsESM
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorldInterface

extension MountWorldAdapter {
    public func savedRide() -> SavedRide? {
        let vehicles = game.vehicleWorld.vehicles
        var ride = waitingRide ?? mounts.savedRide() ?? SavedRide(carrier: nil)
        if ride.carrier == nil, vehicles.core.boardedRiders.contains(.player) {
            ride.carrier = vehicles.core.links[.player]?.carrier
            ride.seat = .vehicle
        }
        ride.lastMount = vehicles.playersLastMount
        return ride == SavedRide(carrier: nil) ? nil : ride
    }

    /// A script's vehicle does not wait: the vehicles take that link themselves.
    public func resumeRide(_ ride: SavedRide?) {
        game.vehicleWorld.vehicles.resumeLastMount(ride?.lastMount)
        waitingRide = ride?.seat == .saddle && ride?.carrier != nil ? ride : nil
    }

    func advanceSavedRide() {
        guard let ride = waitingRide, let mount = ride.carrier else { return }
        guard dragonRidingHost.scripts.bridge?.placement(of: mount) != nil else {
            waitingRide = nil
            return
        }
        guard
            let candidate = mountCandidate(mount),
            let saddle = candidates.saddleBone(of: mount),
            !game.actorGraphWorld.graphs.isStarting(mount)
        else { return }
        guard !candidate.isDead else {
            waitingRide = nil
            return
        }
        guard
            let commands = mounts.resume(
                ride, on: candidate.kind, saddleBone: saddle,
                isStolen: candidate.ownership == .other
            )
        else { return }
        waitingRide = nil
        run(commands)
    }
}
