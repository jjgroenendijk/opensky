// The mounts of the actors whose package rides: a ridden mount runs no package of its own
// (docs/skyrim/ai/ai-process-levels.md#ridden-mounts).

import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension PackageCoordinator {
    func isRidden(_ actor: ReferenceKey) -> Bool {
        mounts.values.contains(actor)
    }

    func updateMount(_ actor: ReferenceKey, rides: Bool) {
        guard let world else { return }
        if rides, mounts[actor] == nil, let mount = world.mountPackageActor(actor) {
            mounts[actor] = mount
            hold(mount)
        } else if !rides, mounts[actor] != nil {
            world.dismountPackageActor(actor)
            letGo(mounts.removeValue(forKey: actor))
        }
    }

    /// The mount's own path and package end, and it picks no other while it is ridden.
    private func hold(_ mount: ReferenceKey) {
        leaveExecution(of: mount)
        settleKeptSeat(of: mount, next: nil)
        world?.stopPackageActor(mount)
        runtime?.setRidden(true, actor: mount)
    }

    /// The mount picks a new package.
    private func letGo(_ mount: ReferenceKey?) {
        guard let mount, !isRidden(mount) else { return }
        runtime?.setRidden(false, actor: mount)
        guard registeredActors[mount] != nil, let clock = world?.packageClock else { return }
        runtime?.forceReevaluate(
            actor: mount, clock: clock, context: conditionContext(clock: clock)
        )
    }

    /// A rider comes off at once when it or its mount is dead, or when the mount is unloaded.
    func endBrokenRides() {
        for (rider, mount) in mounts.sorted(by: { $0.key < $1.key }) {
            let isDead = [rider, mount].contains { world?.packageActorActivity($0) == .dead }
            guard isDead || lostMounts.contains(mount) else { continue }
            world?.dismountPackageActor(rider)
            letGo(mounts.removeValue(forKey: rider))
            goOnFromHere(rider)
        }
        lostMounts = []
    }
}
