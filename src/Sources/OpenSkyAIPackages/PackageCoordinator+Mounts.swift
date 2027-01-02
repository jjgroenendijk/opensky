// The mounts of the actors whose package rides: a ridden mount runs no package of its own
// (docs/skyrim/ai/ai-process-levels.md#ridden-mounts).

import OpenSkyFormatsESM
import OpenSkyWorldInterface

/// How far the ride of an actor whose package rides is.
nonisolated public enum PackageRide: Equatable, Sendable {
    /// The actor stands beside the mount and puts its weapon away.
    case gettingReady
    /// The mount clip plays.
    case gettingOn
    case riding
    /// The dismount clip plays.
    case gettingOff
    case over
}

extension PackageOverrideExecution {
    /// The present step is one that takes its actor on a horse as the actor is loaded.
    var mountsAsLoaded: Bool {
        runner.runningMachines.contains { [.travel, .patrol, .follow, .escort].contains($0.kind) }
    }
}

extension PackageCoordinator {
    /// True until the rider is off, so a mount also stands still while its rider gets off.
    func isRidden(_ actor: ReferenceKey) -> Bool {
        mounts.values.contains(actor)
    }

    /// A mount picks a package again once its rider starts to get off.
    func picksNothing(_ actor: ReferenceKey) -> Bool {
        mounts.contains { $0.value == actor && !gettingOff.contains($0.key) }
    }

    /// The present step of a package that rides can put its actor into the saddle as the actor is
    /// loaded; later the actor walks to its horse. A static-pathing patrol takes nobody off one
    /// (docs/skyrim/world/npc-riding.md). The rider of a loaded save keeps its saddle in its first
    /// update, because a scene gives its package only after it.
    func updateMount(_ actor: ReferenceKey, for execution: PackageOverrideExecution) {
        guard let world else { return }
        if execution.ridesHorse {
            guard
                mounts[actor] == nil, instantEntries.mountsAtOnce(actor),
                execution.mountsAsLoaded,
                let mount = world.mountPackageActor(actor, claimed: mountsClaimed(besides: actor))
            else { return }
            take(mount, for: actor)
        } else if
            !execution.patrolsStatically, mounts[actor] != nil, boardings[actor] == nil,
            !gettingOff.contains(actor), !instantEntries.actors.contains(actor)
        {
            world.dismountPackageActor(actor, atOnce: false)
            settleRide(of: actor)
        }
    }

    /// Ends the rides that are over. A rider comes off at once when it or its mount is dead,
    /// or when the mount is unloaded. A script can also start a dismount.
    func settleRides(by delta: Float) {
        seatSavedRiders()
        advanceSeatChanges(by: delta)
        for rider in boardings.keys.sorted() {
            advanceBoarding(of: rider)
        }
        for (rider, mount) in mounts.sorted(by: { $0.key < $1.key }) {
            let isDead = [rider, mount].contains { world?.packageActorActivity($0) == .dead }
            if isDead || lostMounts.contains(mount) {
                boardings[rider] = nil
                world?.dismountPackageActor(rider, atOnce: true)
            }
            if boardings[rider] == nil, settleRide(of: rider) {
                goOnFromHere(rider)
            }
        }
        lostMounts = []
    }

    /// True when the rider is off its mount.
    @discardableResult
    private func settleRide(of rider: ReferenceKey) -> Bool {
        guard let world, let mount = mounts[rider] else { return false }
        switch world.packageRide(of: rider) {
        case .gettingReady, .gettingOn, .riding: return false
        case .gettingOff:
            if gettingOff.insert(rider).inserted {
                seatChanges[rider] = MountSeatChange(mount: mount)
                pickAgain(mount: mount)
            }
            return false
        case .over:
            mounts[rider] = nil
            seatChanges[rider] = nil
            if gettingOff.remove(rider) == nil {
                pickAgain(mount: mount)
            }
            return true
        }
    }

    /// The mount's own path and package end, and it picks no other while it is ridden.
    func hold(_ mount: ReferenceKey) {
        leaveExecution(of: mount)
        settleKeptSeat(of: mount, next: nil)
        world?.stopPackageActor(mount)
        runtime?.setRidden(true, actor: mount)
    }

    func pickAgain(mount: ReferenceKey) {
        runtime?.setRidden(false, actor: mount)
        guard registeredActors[mount] != nil, let clock = world?.packageClock else { return }
        runtime?.forceReevaluate(
            actor: mount, clock: clock, context: conditionContext(clock: clock)
        )
    }
}
