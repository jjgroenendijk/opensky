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
            landingRequested: dragonOrders.landingRequested, landTimer: dragonOrders.landTimer,
            destination: dragonOrders.travel?.destination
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
        dragonOrders = RiddenDragonOrders()
        dragonOrders.home = drive.transform.feet
        if let dragon = ride.dragon {
            resume(dragon, drive: drive)
        }
        return [
            .raiseOnPlayer(kind.events.riderEnterInstant), .seatPlayer(mount, bone: saddleBone)
        ]
    }

    private func resume(_ dragon: SavedRide.Dragon, drive: PlayerMountDrive) {
        dragonOrders.landTimer = dragon.landTimer
        guard dragon.flies else { return }
        drive.startInAir()
        dragonOrders.landingRequested = dragon.landingRequested
        if let destination = dragon.destination {
            _ = flyToMarker(destination)
        }
    }
}
