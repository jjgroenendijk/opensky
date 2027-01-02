// The actors that get on or off a mount: nobody else can take the mount, and neither of the
// two can die (docs/skyrim/world/mount-death.md).

public import OpenSkyFormatsESM

/// One rider's getting on or off, with the time its mark still lasts.
nonisolated struct MountSeatChange: Equatable, Sendable {
    /// Counted from the walk to the mount, and again from the start of getting off.
    static let markSeconds: Float = 8

    let mount: ReferenceKey
    var secondsLeft = markSeconds
}

extension PackageCoordinator {
    public func holdsDeath(of key: ReferenceKey) -> Bool {
        seatChanges.contains { $0.key == key || $0.value.mount == key }
    }

    /// The mounts that another actor than `actor` is getting on or off.
    func mountsClaimed(besides actor: ReferenceKey) -> Set<ReferenceKey> {
        Set(seatChanges.filter { $0.key != actor }.map(\.value.mount))
    }

    /// A mark ends with its time, and with a rider or a mount that was unloaded.
    func advanceSeatChanges(by delta: Float) {
        seatChanges = seatChanges.compactMapValues { change in
            var change = change
            change.secondsLeft -= max(delta, 0)
            return change.secondsLeft > 0 ? change : nil
        }.filter { registeredActors[$0.key] != nil && !lostMounts.contains($0.value.mount) }
    }
}
