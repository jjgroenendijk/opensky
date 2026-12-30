// The player's ride in a save (docs/skyrim/world/riding.md#saving-and-loading).

import OpenSkyFormatsESM
import OpenSkyRenderCore
public import OpenSkyWorldInterface

extension MountCoordinator {
    /// Nil on foot, and while the player gets on or off, when no save is made.
    public func savedRide() -> SavedRide? {
        guard let drive, phase == .riding else { return nil }
        guard drive.kind == .dragon else { return SavedRide(carrier: drive.mount) }
        return SavedRide(carrier: drive.mount, dragon: SavedRide.Dragon(
            flies: drive.flight?.phase.isFlying == true,
            waitingOrder: dragonOrders.isLanding ? .land : dragonOrders.travel.waiting,
            isFlightMarked: dragonOrders.travel.isFlightMarked,
            landTimer: dragonOrders.landTimer, orbitMarker: dragonOrders.orbitMarker
        ))
    }

    /// Puts the player of a loaded save in the saddle, with no clip and no theft. Nil while the
    /// player's graph or the mount cannot take it yet.
    public func resume(
        _ ride: SavedRide, on kind: MountKind, saddleBone: String, isStolen: Bool
    ) -> [MountCommand]? {
        guard
            !isActive, let mount = ride.carrier, let world,
            world.riderTakes(kind.events.riderEnterInstant),
            let start = world.takeMount(mount, kind: kind, saddleBone: saddleBone)
        else { return nil }
        let drive = PlayerMountDrive(start)
        drive.settings = settings
        drive.flightSettings = flightSettings
        drive.flightSettings.flightRadius = start.flightRadius
        drive.isSteerable = true
        self.drive = drive
        lastMount = mount
        ridesStolenMount = isStolen
        phase = .riding
        startDragonOrders(drive)
        if let dragon = ride.dragon {
            resume(dragon, drive: drive)
        }
        return [
            .raiseOnPlayer(kind.events.riderEnterInstant), .seatPlayer(mount, bone: saddleBone)
        ]
    }

    private func resume(_ dragon: SavedRide.Dragon, drive: PlayerMountDrive) {
        dragonOrders.landTimer = dragon.landTimer
        dragonOrders.orbitMarker = dragon.orbitMarker ?? dragonOrders.orbitMarker
        guard dragon.flies else { return }
        drive.startInAir()
        dragonOrders.travel.restore(
            waiting: dragon.waitingOrder, isFlightMarked: dragon.isFlightMarked
        )
    }
}
