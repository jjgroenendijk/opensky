// Who rides what, in a save (docs/skyrim/world/riding.md#saving-and-loading).

import OpenSkyFormatsESM
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `RuntimeStateRideSave` reads from the session.
@MainActor
public protocol RuntimeStateRideHost: AnyObject, SendableMetatype {
    var mountWorld: any MountWorldPort { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
    var worldState: any WorldStateStorePort { get }
}

@MainActor
enum RuntimeStateRideSave {
    /// Runs just before the snapshot. The tether of a cart to its horse is not kept.
    static func store(from game: any RuntimeStateRideHost) {
        var rides = game.packages.savedRides().mapValues { SavedRide(carrier: $0) }
        let vehicles = game.vehicleWorld.vehicles.core
        for rider in vehicles.boardedRiders {
            rides[rider] = SavedRide(carrier: vehicles.links[rider]?.carrier, seat: .vehicle)
        }
        rides[.player] = game.mountWorld.savedRide()
        _ = take(from: game.worldState)
        for (rider, ride) in rides.sorted(by: { $0.key < $1.key }) {
            game.worldState.set(ride, for: rider)
        }
    }

    /// Runs after the rides and the packages of the replaced session ended.
    static func restore(into game: any RuntimeStateRideHost) {
        let saved = take(from: game.worldState)
        game.mountWorld.resumeRide(saved[.player])
        let mounts = saved.filter { $0.key != .player && $0.value.seat == .saddle }
        game.packages.resumeRides(mounts.compactMapValues(\.carrier))
        for (rider, ride) in saved.sorted(by: { $0.key < $1.key }) where ride.seat == .vehicle {
            guard
                let vehicle = ride.carrier,
                game.scripts.bridge?.placement(of: vehicle) != nil
            else { continue }
            game.vehicleWorld.setVehicle(rider, vehicle: vehicle)
        }
    }

    /// Takes the rides out of the store, where they would only go stale.
    private static func take(from store: any WorldStateStorePort) -> [ReferenceKey: SavedRide] {
        var saved: [ReferenceKey: SavedRide] = [:]
        for rider in store.sortedDirtyKeys() {
            guard let ride = store.component(SavedRide.self, for: rider) else { continue }
            saved[rider] = ride
            store.reset(.savedRide, for: rider)
        }
        return saved
    }
}
