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
        let own = [victim, placedBase?(victim)].compactMap(\.self)
            .compactMap { worldState.component(ActorFactionState.self, for: $0) }
        return victim == faction || (own + memberships(ofBase: victim))
            .contains { $0.isMember(of: faction) }
    }

    /// The factions of the actors placed from `base`, script changes included; the
    /// record's own list when the session keeps none of them. A Unique base holds the ranks
    /// itself.
    func memberships(ofBase base: ReferenceKey) -> [ActorFactionState] {
        if let own = worldState.component(ActorFactionState.self, for: base) {
            return [own]
        }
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
