// Friends let the player take cheap things that belong to their faction. UESP
// "Skyrim:Disposition", Relationship Rank: the allowance works "only on items that
// belong to that person's faction, not items that are owned by that person".
// See docs/skyrim/crime/bounty.md.

public import OpenSkyCrimeInterface
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData

/// The favour rule: values in, gold out.
public enum FavourAllowance {
    /// The allowance of the lowest friendly rank among the player's friends who belong to
    /// `faction`, or nil when none does. Only ranks a script set count, never a `RELA`.
    public static func gold(
        in faction: ReferenceKey,
        playerRelationships: ActorRelationshipState,
        memberships: (ReferenceKey) -> ActorFactionState?,
        settings: CrimeSettings
    ) -> Int32? {
        playerRelationships.overrides.filter { override in
            override.rank >= 1 && memberships(override.other)?.isMember(of: faction) == true
        }.map(\.rank).min().flatMap(settings.favourAllowance(forRank:))
    }
}

extension CrimeRuntime {
    /// Nil for a faction that may not own things: the game counts no friends there.
    func favourAllowance(
        in faction: ReferenceKey, memberships: (ReferenceKey) -> ActorFactionState?
    ) -> Int32? {
        guard factions.faction(key: faction)?.faction.flags.contains(.canBeOwner) == true
        else { return nil }
        return FavourAllowance.gold(
            in: faction,
            playerRelationships: relationships(of: .player),
            memberships: memberships,
            settings: settings
        )
    }
}
