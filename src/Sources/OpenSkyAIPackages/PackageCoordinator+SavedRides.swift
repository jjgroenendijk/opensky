// Which actor rides which mount, for a save
// (docs/skyrim/world/riding.md#saving-and-loading).

public import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension PackageCoordinator {
    /// The mount of each rider in the saddle. One that still waits for its rider since the
    /// load goes into the next save too.
    public func savedRides() -> [ReferenceKey: ReferenceKey] {
        let seated = mounts.filter { boardings[$0.key] == nil && !gettingOff.contains($0.key) }
        return instantEntries.waitingRides.merging(seated) { _, seated in seated }
    }

    /// Gives each rider of a loaded save its mount once the rider is loaded, and leaves every
    /// other actor of it on foot. Call it after `sessionReplaced()`.
    public func resumeRides(_ rides: [ReferenceKey: ReferenceKey]) {
        instantEntries.resume(rides)
    }

    /// The seat needs no test and no clip. A rider whose mount is gone stands.
    func seatSavedRiders() {
        guard let world else { return }
        for (rider, mount) in instantEntries.waitingRides.sorted(by: { $0.key < $1.key }) {
            guard registeredActors[rider] != nil, world.packageActorPosition(rider) != nil else {
                continue
            }
            instantEntries.waitingRides[rider] = nil
            if mounts[rider] == nil, world.seatPackageActor(rider, onSaved: mount) {
                take(mount, for: rider)
            }
        }
    }
}
