// The actor a story event names for an owner, which is an actor base or a faction.
// See docs/skyrim/quests/story-manager.md#items-the-player-gets-and-drops.

import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldState

extension CrimeOwnershipWorld {
    func storyActor(of owner: ReferenceOwner) -> ReferenceKey? {
        switch owner {
        case let .actor(base): residentActor(placedFrom: base)
        case let .faction(faction, _): authoredMember(of: faction) ?? uniqueMember(of: faction)
        }
    }

    func storyActor(sharingBaseOf actor: ReferenceKey) -> ReferenceKey? {
        (rolledBase(of: actor) ?? actorBaseKey(of: actor)).flatMap(residentActor(placedFrom:))
    }

    /// The base of an actor after the roll of a leveled one.
    func rolledBase(of actor: ReferenceKey) -> ReferenceKey? {
        world.socialProfile(of: actor)?.base.map(ReferenceKey.init(resolved:))
    }

    /// - Returns: the actors that got full AI processing since the last call.
    @discardableResult
    func updateFullAIActors() -> Set<ReferenceKey> {
        let present = world.references?.residentActorEntries().map(\.key) ?? []
        return fullAIActors.update(to: Set(present).subtracting([.player]))
    }

    /// The first conscious, living actor whose own record puts it in `faction`.
    private func authoredMember(of faction: ReferenceKey) -> ReferenceKey? {
        updateFullAIActors()
        return fullAIActors.actors.first { actor in
            !world.isDead(actor) && !world.isUnconscious(actor)
                && isAuthoredMember(actor, of: faction)
        }
    }

    /// Whether the record of `actor` gives it a rank of 0 or more in `faction`.
    func isAuthoredMember(_ actor: ReferenceKey, of faction: ReferenceKey) -> Bool {
        guard let runtime, let authored = runtime.authoredFactions else { return false }
        let rank = (rolledBase(of: actor) ?? actorBaseKey(of: actor)).flatMap {
            authored.memberships(ofBase: $0, factions: runtime.factions).rank(in: faction)
        }
        return (rank ?? -1) >= 0
    }

    /// The first unique actor in the faction now, dead ones too, in data order.
    private func uniqueMember(of faction: ReferenceKey) -> ReferenceKey? {
        residents
            .filter { world.crimeFavourTerms(of: $0, target: nil)?.witnessIsUnique == true }
            .filter { world.factionMemberships(of: $0)?.isMember(of: faction) == true }
            .compactMap { actor in
                (rolledBase(of: actor) ?? actorBaseKey(of: actor)).map { (base: $0, actor: actor) }
            }
            .min { $0.base < $1.base }?.actor
    }

    private var residents: [ReferenceKey] {
        world.references?.residentActorEntries().map(\.key).sorted() ?? []
    }
}
