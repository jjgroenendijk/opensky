// Friends let the player take cheap things that belong to their faction. UESP
// "Skyrim:Disposition", Relationship Rank: the allowance works "only on items that
// belong to that person's faction, not items that are owned by that person".
// See docs/skyrim/crime/bounty.md.

public import OpenSkyCrimeInterface
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface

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

extension CrimeCoordinator {
    /// Clears the stolen flag on what the player stole from a friend's faction, when
    /// the friend's allowance covers it. Runs every tick, and acts only when a
    /// relationship, a membership, or the record of stolen items changed.
    public func advanceFavour() {
        guard let runtime = reporter?.runtime else { return }
        favourRevision = runtime.forgiveFavouredThefts(since: favourRevision, world: world)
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

    /// Clears what the friends' allowances cover. Returns the revision it acted on, or
    /// `seen` when nothing changed since.
    func forgiveFavouredThefts(since seen: UInt64?, world: any CrimeSessionWorld) -> UInt64? {
        guard let inventory = world.inventory else { return seen }
        let revision = revision(of: [.relationships, .factions, .stolenOrigins])
        guard revision != seen else { return seen }
        for origin in stolenOrigins().origins {
            guard
                let allowance = favourAllowance(
                    in: origin.owner, memberships: { world.factionMemberships(of: $0) }
                ),
                world.itemValue(of: origin.item) <= Int64(allowance)
            else { continue }
            inventory.clearStolen(origin.item, count: origin.count, in: .player)
            forgetStolen(origin.item, from: origin.owner)
        }
        return revision
    }
}
