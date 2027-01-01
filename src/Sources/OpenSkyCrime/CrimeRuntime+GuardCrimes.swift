// Reads and writes the list of crimes each guard chases the player for.

import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import OpenSkyWorldState

extension CrimeRuntime {
    /// The crime in front of the list of `guardKey`. Nil when it chases for an old bounty only.
    func newestCrime(of guardKey: ReferenceKey) -> CrimeKind? {
        worldState.component(GuardCrimeList.self, for: guardKey)?.crimes.first
    }

    func addCrime(_ kind: CrimeKind, to guardKey: ReferenceKey) {
        // An escape only adds its price to the bounty.
        guard kind != .escape else { return }
        var list = worldState.component(GuardCrimeList.self, for: guardKey) ?? GuardCrimeList()
        list.crimes.insert(kind, at: 0)
        worldState.set(list, for: guardKey, in: worldState.delta(for: guardKey)?.cell)
    }

    /// The pursuit of each guard that `ended` names is over.
    func dropGuardCrimes(where ended: (ReferenceKey) -> Bool) {
        for key in worldState.sortedDirtyKeys()
            where worldState.component(GuardCrimeList.self, for: key) != nil && ended(key)
        {
            worldState.reset(.guardCrimes, for: key)
        }
    }
}
