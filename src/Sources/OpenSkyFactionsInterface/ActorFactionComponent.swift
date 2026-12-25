// One actor's runtime faction memberships, as a world-state component. Seeded
// from the NPC_ `SNAM` run the first time anything asks, then moved by quests
// and scripts. Dropped once empty, so seeding an actor with no memberships
// writes nothing. See docs/skyrim/ai/hostility.md and docs/skyrim/formats/factions.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// One membership: the faction and the rank the actor holds in it.
///
/// The rank is signed because `ActorBase.FactionMembership.rank` is — xEdit
/// reads `itS8` and vanilla authors negative ranks to mean "a member the rank
/// titles do not name".
nonisolated public struct ActorFactionMembership: Equatable, Sendable, Comparable {
    public let faction: ReferenceKey
    public let rank: Int8

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.faction == rhs.faction ? lhs.rank < rhs.rank : lhs.faction < rhs.faction
    }

    public init(faction: ReferenceKey, rank: Int8) {
        self.faction = faction
        self.rank = rank
    }
}

/// Every faction one actor belongs to, in the order it joined them: the `SNAM` run of
/// its base first, because the vendor walk reads them in that order
/// (docs/skyrim/items/vendor-factions.md). One entry per faction: joining again changes the rank.
nonisolated public struct ActorFactionState: WorldStateComponent, Sendable {
    public private(set) var memberships: [ActorFactionMembership]

    public static var componentKind: WorldStateComponentKind {
        .factions
    }

    public var isEmpty: Bool {
        memberships.isEmpty
    }

    public var count: Int {
        memberships.count
    }

    /// Just the factions, in the same order, for a caller that does not care
    /// about ranks.
    public var factions: [ReferenceKey] {
        memberships.map(\.faction)
    }

    /// Normalizes on the way in, so a save from another load order restores a valid
    /// component. A faction the load order no longer resolves is kept, so removing a
    /// plugin does not destroy progress.
    public init(memberships: [ActorFactionMembership] = []) {
        var slots: [ReferenceKey: Int] = [:]
        var kept: [ActorFactionMembership] = []
        for membership in memberships {
            if let slot = slots[membership.faction] {
                kept[slot] = membership
            } else {
                slots[membership.faction] = kept.count
                kept.append(membership)
            }
        }
        self.memberships = kept
    }

    /// The factions the actor is in. A listing at exactly -1 is no membership
    /// (docs/skyrim/scripting/papyrus-faction-natives.md#faction-ranks).
    public var joinedFactions: [ReferenceKey] {
        memberships.filter { $0.rank != -1 }.map(\.faction)
    }

    /// False at rank -1, and true below it.
    public func isMember(of faction: ReferenceKey) -> Bool {
        (rank(in: faction) ?? -1) != -1
    }

    /// Rank -1 lists a potential member, such as a potential follower, which
    /// `GetInFaction` and `IsInFaction` do not count (ck.uesp.net "IsInFaction - Actor").
    func countsAsMember(of faction: ReferenceKey) -> Bool {
        (rank(in: faction) ?? -1) >= 0
    }

    /// The rank the actor is listed with, or nil without a listing — which is not
    /// the same as rank 0, a rank vanilla authors freely.
    public func rank(in faction: ReferenceKey) -> Int8? {
        memberships.first { $0.faction == faction }?.rank
    }

    /// The state after joining `faction` at `rank`, or changing the rank when
    /// the actor is already a member.
    public func joining(_ faction: ReferenceKey, rank: Int8) -> ActorFactionState {
        ActorFactionState(
            memberships: memberships + [ActorFactionMembership(faction: faction, rank: rank)]
        )
    }

    /// The state without the listing of `faction`, unchanged when there is none.
    public func leaving(_ faction: ReferenceKey) -> ActorFactionState {
        guard rank(in: faction) != nil else { return self }
        return ActorFactionState(memberships: memberships.filter { $0.faction != faction })
    }
}

nonisolated extension WorldStateComponentKind {
    /// Every faction one actor currently belongs to, and the rank it holds in each.
    /// A slot of its own for the reason `perks` is one: a membership moves on a
    /// quest stage or a script call, while the actor values beside it are rewritten
    /// sixty times a second. It is also the input to the hostility derivation,
    /// which is why it must be a component and not a re-read of the NPC_ record: an
    /// actor the player has joined to a faction has to stay joined across a reload.
    public static let factions = Self(rawValue: "factions", order: 16, affectsCellBuild: false)
}
