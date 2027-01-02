// The deaths a mount or `StartDeferredKill` holds back (docs/skyrim/world/mount-death.md), and
// the dying timers in a save.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyWorldState

extension RagdollCoordinator {
    /// Notes a kill of an actor whose death is held. It comes when the hold ends, also when the
    /// actor has healed. False when nothing holds the death.
    public func tryHeldDeath(of key: ReferenceKey) -> Bool {
        guard world.zeroHealthOutcome(of: key, killer: nil) == .held else { return false }
        if key == .player {
            playerDeath.noteTriedDeath()
        } else {
            triedDeaths.insert(key)
        }
        return true
    }

    /// Runs just before the snapshot of a save.
    public func storeDyingTimes() {
        _ = takeDyingTimes()
        for (key, actor) in (runtime?.dying ?? [:]).sorted(by: { $0.key < $1.key }) {
            store.set(
                SavedDyingTime(secondsLeft: actor.secondsLeft, killer: actor.killer), for: key
            )
        }
    }

    /// The timers of a loaded save go on. Those of the world it replaced are dropped.
    func resumeDyingTimes() {
        runtime?.dying = takeDyingTimes().mapValues {
            DyingActor(killer: $0.killer, secondsLeft: $0.secondsLeft)
        }
    }

    /// Takes the timers out of the store, where they would only go stale.
    private func takeDyingTimes() -> [ReferenceKey: SavedDyingTime] {
        var saved: [ReferenceKey: SavedDyingTime] = [:]
        for key in store.sortedDirtyKeys() {
            guard let time = store.component(SavedDyingTime.self, for: key) else { continue }
            saved[key] = time
            store.reset(.savedDyingTime, for: key)
        }
        return saved
    }
}
