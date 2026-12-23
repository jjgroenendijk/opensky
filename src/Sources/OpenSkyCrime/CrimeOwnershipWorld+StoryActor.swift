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
        actorBaseKey(of: actor).flatMap(residentActor(placedFrom:))
    }

    /// The first conscious, living actor whose own record puts it in `faction`.
    private func authoredMember(of faction: ReferenceKey) -> ReferenceKey? {
        guard let runtime, let authored = runtime.authoredFactions else { return nil }
        return residents.first { actor in
            guard !world.isDead(actor), !world.isUnconscious(actor) else { return false }
            let rank = actorBaseKey(of: actor).flatMap {
                authored.memberships(ofBase: $0, factions: runtime.factions).rank(in: faction)
            }
            return (rank ?? -1) >= 0
        }
    }

    /// The first unique actor in the faction now, dead ones too, in data order.
    private func uniqueMember(of faction: ReferenceKey) -> ReferenceKey? {
        residents
            .filter { world.crimeFavourTerms(of: $0, target: nil)?.witnessIsUnique == true }
            .filter { world.factionMemberships(of: $0)?.isMember(of: faction) == true }
            .compactMap { actor in actorBaseKey(of: actor).map { (base: $0, actor: actor) } }
            .min { $0.base < $1.base }?.actor
    }

    private var residents: [ReferenceKey] {
        world.references?.residentActorEntries().map(\.key).sorted() ?? []
    }
}
