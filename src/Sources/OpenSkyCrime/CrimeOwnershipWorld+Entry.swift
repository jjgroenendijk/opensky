// Who may stay in an owned cell: its owner, a member of the owning faction, and a friend of
// either (docs/skyrim/crime/bounty.md#trespass).

import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

extension CrimeOwnershipWorld {
    /// The rank from which a relationship counts as a friend.
    private static let friendRank: Int8 = 1
    /// The player's `NPC_` record, which a `RELA` names.
    private static let playerBase = FormID(0x7)

    /// Whether `key` may stay in a cell that `owner` owns.
    func mayEnter(_ key: ReferenceKey, ownedBy owner: ReferenceOwner) -> Bool {
        admitsOwner(of: key, to: owner)
            || CrimeActor(base: actorBaseKey(of: key), memberships: memberships(of: key))
            .mayUse(owner)
            || (key == .player && isPlayerFriend(of: owner))
    }

    private func memberships(of key: ReferenceKey) -> ActorFactionState {
        world.factionMemberships(of: key) ?? ActorFactionState()
    }

    /// An actor that somebody owns: its `NPC_` owner stands in for it, and its faction owner
    /// must be the cell's.
    private func admitsOwner(of key: ReferenceKey, to owner: ReferenceOwner) -> Bool {
        switch actorOwner(of: key) {
        case let .actor(base)?:
            let states = runtime?.memberships(ofBase: base) ?? []
            return owner.key == base
                || states.contains { CrimeActor(memberships: $0).mayUse(owner) }
        case let .faction(faction, _)?:
            return owner.key == faction
        case nil:
            return false
        }
    }

    private func actorOwner(of key: ReferenceKey) -> ReferenceOwner? {
        if let scripted = scriptedOwner?(key) {
            return scripted
        }
        guard
            let actor = world.references?.referenceEntry(key: key)?.placedActor,
            let owner = actor.details.links["XOWN"], !owner.isNull
        else { return nil }
        return ownership?.owner(of: RecordOwnership(owner: owner))
    }

    /// An `NPC_` owner by the relationship itself; a faction owner by the friends that
    /// scripts made there.
    func isPlayerFriend(of owner: ReferenceOwner) -> Bool {
        switch owner {
        case let .actor(base): playerRank(withBase: base) >= Self.friendRank
        case let .faction(faction, _): favourAllowance(in: faction) != nil
        }
    }

    /// The rank a script set with an actor of `base`, else the `RELA` record's, else 0.
    func playerRank(withBase base: ReferenceKey) -> Int8 {
        let scripted = runtime?.relationships(of: .player).overrides
            .filter { $0.other == base || actorBaseKey(of: $0.other) == base }.map(\.rank).max()
        return scripted ?? authoredPlayerRank(withBase: base) ?? 0
    }

    private func authoredPlayerRank(withBase base: ReferenceKey) -> Int8? {
        guard
            let relationships, let pluginName,
            let local = runtime?.factions.localFormID(of: base, inPlugin: pluginName),
            let player = relationships.resolvedID(Self.playerBase, fromPlugin: pluginName),
            let other = relationships.resolvedID(local, fromPlugin: pluginName),
            let rank = relationships.rank(between: player, and: other)?.signedRank
        else { return nil }
        return Int8(clamping: rank)
    }
}
