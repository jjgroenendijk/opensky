// Who a theft is a crime against, and what a charge reads of the victim and the witnesses.
// See docs/skyrim/crime/theft.md.

import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData

extension CrimeOwnershipWorld {
    func theftVictim(
        of event: CrimeEvent, owner: ReferenceOwner, ownersCount: Bool
    ) -> CrimeParty? {
        if ownersCount, let near = loadedOwner(owner, minding: event) {
            return crimeParty(near, for: .theft)
        }
        switch owner {
        case let .actor(base):
            guard
                let runtime,
                runtime.authoredFactions?.isUnique(base: base, factions: runtime.factions) == true
            else { return nil }
            let loaded = residentActor(placedFrom: base)
            return (loaded ?? placedActor(from: base)).map { party($0, base: base, for: .theft) }
        case let .faction(faction, _):
            return uniqueMember(of: faction)
        }
    }

    func crimeParty(_ actor: ReferenceKey, for kind: CrimeKind) -> CrimeParty {
        party(actor, base: actorBaseKey(of: actor), for: kind)
    }

    func isHostile(_ witness: ReferenceKey, toward victim: ReferenceKey) -> Bool {
        guard witness != victim, let profile = world.socialProfile(of: witness)
        else { return false }
        let terms = world.alarmReaction(of: witness, toward: victim)
        return CrimeAlarmRules.isHostile(
            aggression: profile.aiData.aggression,
            reaction: CrimeAlarmRules.reaction(
                relationship: terms?.relationship, faction: terms?.faction
            ),
            isAngry: false, criminalTargetsWitness: false,
            isMarked: world.isAttackedOnSight(victim)
        )
    }

    /// The factions in the `CRGR` form list of `faction`.
    func sharedCrimeFactions(of faction: ReferenceKey) -> Set<ReferenceKey> {
        guard
            let resolved = runtime?.factions.faction(key: faction),
            let list = resolved.faction.sharedCrimeFactionList,
            let lists = formLists,
            let listID = lists.resolvedID(list, fromPlugin: resolved.sourcePlugin),
            let entries = lists.flattened(listID)?.entries
        else { return [] }
        return Set(entries.compactMap { $0.map(ReferenceKey.init(resolved:)) })
    }

    private func party(
        _ key: ReferenceKey, base: ReferenceKey?, for kind: CrimeKind
    ) -> CrimeParty {
        let profile = world.socialProfile(of: key)
        let faction = world.commander(of: key) != nil
            ? nil : profile.map(\.crimeFaction) ?? base.flatMap(authoredCrimeFaction(ofBase:))
        var party = CrimeParty(key: key, crimeFaction: faction)
        party.isGuard = runtime?.factions.guardFactionKey.flatMap { guards in
            profile.flatMap { GuardRecognition.policedFaction(of: $0, guardFaction: guards) }
        } != nil
        if let faction {
            party.sharedCrimeFactions = sharedCrimeFactions(of: faction)
            party.charges = CrimeGoldTable(prices: runtime?.prices(of: faction)).bounty(
                for: CrimeEvent(kind: kind, perpetrator: .player, stolenValue: 1)
            ) != 0
        } else {
            party.ownersCrimeFaction = ownersCrimeFaction(of: key)
        }
        return party
    }

    private func loadedOwner(
        _ owner: ReferenceOwner, minding event: CrimeEvent
    ) -> ReferenceKey? {
        world.livingActors().map(\.key).first { key in
            let owns = switch owner {
            case let .actor(base): actorBaseKey(of: key) == base
            case let .faction(faction, _):
                world.factionMemberships(of: key)?.isMember(of: faction) == true
            }
            return owns && !ignoresCrime(event, witness: key)
        }
    }

    private func placedActor(from base: ReferenceKey) -> ReferenceKey? {
        locations?.uniqueActorReferences[base]
    }

    /// The first unique `NPC_`, in form order, that its record puts in `faction` and that has
    /// an actor in the world.
    private func uniqueMember(of faction: ReferenceKey) -> CrimeParty? {
        let base = uniqueMembers[faction] ?? {
            let found = findUniqueMember(of: faction)
            uniqueMembers[faction] = .some(found)
            return found
        }()
        guard let base, let actor = placedActor(from: base) else { return nil }
        return party(actor, base: base, for: .theft)
    }

    private func findUniqueMember(of faction: ReferenceKey) -> ReferenceKey? {
        guard let runtime, let authored = runtime.authoredFactions else { return nil }
        return locations?.uniqueActorReferences.keys.sorted().first { base in
            authored.isUnique(base: base, factions: runtime.factions) && authored
                .memberships(ofBase: base, factions: runtime.factions).isMember(of: faction)
        }
    }
}
