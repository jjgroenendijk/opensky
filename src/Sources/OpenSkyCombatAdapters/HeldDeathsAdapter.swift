// The deaths that a mount, a boarding, or a flight holds back.

import OpenSkyFormatsESM
public import OpenSkySessionInterface

/// What `HeldDeathsAdapter` reads from the session.
@MainActor
public protocol HeldDeathsHost: AnyObject, SendableMetatype {
    var dragonFlight: any DragonFlightPort { get }
    var mounts: any MountPort { get }
    var packages: any PackagePort { get }
}

/// Part of `RagdollWorldAdapter`, over its own narrow host.
struct HeldDeathsAdapter {
    let game: any HeldDeathsHost

    /// A dragon in the air dies when it is down.
    func flightHolds(_ key: ReferenceKey) -> Bool {
        game.dragonFlight.holdsDeath(of: key)
    }

    /// A rider and a mount do not die while one gets on or off the other.
    func mountHolds(_ key: ReferenceKey) -> Bool {
        game.mounts.holdsDeath(of: key) || game.packages.holdsDeath(of: key)
    }
}
