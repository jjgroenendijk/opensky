// The mounts of the actors whose package rides: a ridden mount runs no package of its own
// (docs/skyrim/ai/ai-process-levels.md#ridden-mounts).

import OpenSkyFormatsESM
import OpenSkyWorldInterface

/// How far the ride of an actor whose package rides is.
nonisolated public enum PackageRide: Equatable, Sendable {
    case riding
    /// The dismount clip plays.
    case gettingOff
    case over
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

    /// A static-pathing patrol takes its actor on a horse only as the actor is loaded, and
    /// never off one (docs/skyrim/world/npc-riding.md#static-patrols).
    func updateMount(_ actor: ReferenceKey, for execution: PackageOverrideExecution) {
        guard let world else { return }
        let isStatic = execution.patrolsStatically
        if execution.ridesHorse {
            guard
                mounts[actor] == nil, !isStatic || instantEntries.actors.contains(actor),
                let mount = world.mountPackageActor(actor)
            else { return }
            mounts[actor] = mount
            hold(mount)
        } else if !isStatic, mounts[actor] != nil, !gettingOff.contains(actor) {
            world.dismountPackageActor(actor, atOnce: false)
            settleRide(of: actor)
        }
    }

    /// Ends the rides that are over. A rider comes off at once when it or its mount is dead,
    /// or when the mount is unloaded. A script can also start a dismount.
    func settleRides() {
        for (rider, mount) in mounts.sorted(by: { $0.key < $1.key }) {
            let isDead = [rider, mount].contains { world?.packageActorActivity($0) == .dead }
            if isDead || lostMounts.contains(mount) {
                world?.dismountPackageActor(rider, atOnce: true)
            }
            if settleRide(of: rider) {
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
        case .riding: return false
        case .gettingOff:
            if gettingOff.insert(rider).inserted {
                pickAgain(mount: mount)
            }
            return false
        case .over:
            mounts[rider] = nil
            if gettingOff.remove(rider) == nil {
                pickAgain(mount: mount)
            }
            return true
        }
    }

    /// The mount's own path and package end, and it picks no other while it is ridden.
    private func hold(_ mount: ReferenceKey) {
        leaveExecution(of: mount)
        settleKeptSeat(of: mount, next: nil)
        world?.stopPackageActor(mount)
        runtime?.setRidden(true, actor: mount)
    }

    private func pickAgain(mount: ReferenceKey) {
        runtime?.setRidden(false, actor: mount)
        guard registeredActors[mount] != nil, let clock = world?.packageClock else { return }
        runtime?.forceReevaluate(
            actor: mount, clock: clock, context: conditionContext(clock: clock)
        )
    }
}
