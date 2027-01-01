// Which crime faction a seen beast change is charged to.
// See docs/skyrim/crime/bounty.md and docs/skyrim/actors/beast-forms.md#the-crime.

import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CrimeOwnershipWorld {
    /// The witness's crime faction, else the one its own owner gives. The cell's owner and
    /// the place's faction are not asked.
    func beastChangeFaction(witness: ReferenceKey) -> ReferenceKey? {
        if let own = world.socialProfile(of: witness)?.crimeFaction {
            return own
        }
        return ownersCrimeFaction(of: witness)
    }

    /// The crime faction of the owner on `actor` itself.
    func ownersCrimeFaction(of actor: ReferenceKey) -> ReferenceKey? {
        switch actorOwner(of: actor) {
        case nil:
            return nil
        case let .faction(faction, _):
            return nearestMember(of: faction)
                .flatMap { world.socialProfile(of: $0)?.crimeFaction }
        case let .actor(base):
            let resident = residentActor(placedFrom: base)
                .flatMap { world.socialProfile(of: $0)?.crimeFaction }
            return resident ?? authoredCrimeFaction(ofBase: base)
        }
    }

    /// The owner a script set on the actor, else its `XOWN`.
    private func actorOwner(of actor: ReferenceKey) -> ReferenceOwner? {
        if let scripted = scriptedOwner?(actor) {
            return scripted
        }
        let details = world.references?.referenceEntry(key: actor)?.placedActor?.details
        guard let owner = details?.links["XOWN"], !owner.isNull else { return nil }
        return ownership?.owner(of: RecordOwnership(owner: owner))
    }

    /// The living member of `faction` that stands nearest to the player.
    private func nearestMember(of faction: ReferenceKey) -> ReferenceKey? {
        guard let player = world.playerFeet else { return nil }
        return world.livingActors()
            .filter { world.factionMemberships(of: $0.key)?.isMember(of: faction) == true }
            .min {
                simd_distance_squared($0.feet, player) < simd_distance_squared($1.feet, player)
            }?.key
    }

    func residentActor(placedFrom base: ReferenceKey) -> ReferenceKey? {
        updateFullAIActors()
        return fullAIActors.actors.first {
            actorBaseKey(of: $0) == base || rolledBase(of: $0) == base
        }
    }

    func authoredCrimeFaction(ofBase base: ReferenceKey) -> ReferenceKey? {
        guard let runtime else { return nil }
        return runtime.authoredFactions?.crimeFaction(ofBase: base, factions: runtime.factions)
    }
}
