// The factions of a crime's victim, which decide whether its own crime faction reports the
// crime (docs/skyrim/crime/bounty.md).

import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyWorldState

extension CrimeRuntime {
    /// Whether the crime's victim belongs to the faction that would charge for it: a
    /// placed actor by its memberships, an `NPC_` base by `memberships(ofBase:)`, or the
    /// faction itself.
    func isMember(_ victim: ReferenceKey, of faction: ReferenceKey) -> Bool {
        let placed = worldState.component(ActorFactionState.self, for: victim)
        return victim == faction || placed?.isMember(of: faction) == true
            || memberships(ofBase: victim).contains { $0.isMember(of: faction) }
    }

    /// The factions of the actors placed from `base`, script changes included; the
    /// record's own list when the session keeps none of them.
    func memberships(ofBase base: ReferenceKey) -> [ActorFactionState] {
        let placed = placedBase.map { placedBase in
            worldState.sortedDirtyKeys().compactMap { key -> ActorFactionState? in
                guard let state = worldState.component(ActorFactionState.self, for: key) else {
                    return nil
                }
                return placedBase(key) == base ? state : nil
            }
        } ?? []
        guard placed.isEmpty else { return placed }
        return authoredFactions.map { [$0.memberships(ofBase: base, factions: factions)] } ?? []
    }
}
