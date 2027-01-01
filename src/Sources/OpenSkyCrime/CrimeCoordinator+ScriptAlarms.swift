// The crimes a script reports. Each goes the way of a crime in play, so the notice, the
// witnesses, and the guards come along. See docs/skyrim/crime/script-alarms.md.

import OpenSkyConditions
public import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM

extension CrimeCoordinator: CrimeScriptAlarms {
    public func sendAssaultAlarm(from actor: ReferenceKey) -> Bool {
        ScriptAlarmSteps(owner: self).assault(on: actor)
        return !isGuard(actor) && !world.isUnconscious(actor) && !world.isPlayerTeammate(actor)
    }

    public func assaultAlarmMember(of faction: ReferenceKey) -> ReferenceKey? {
        let watching = Set(reporter?.witnesses.witnesses(of: .player) ?? [])
        return owners.actorsNearPlayer().first {
            watching.contains($0) && owners.isAuthoredMember($0, of: faction)
        }
    }

    public func sendTrespassAlarm(from actor: ReferenceKey, against criminal: ReferenceKey) {
        ScriptAlarmSteps(owner: self).trespass(caughtBy: actor, criminal: criminal)
    }

    public func sendStealAlarm(of object: AlarmedObject, by thief: ReferenceKey) {
        guard
            let reporter, reportsPlayerCrimes,
            ScriptAlarmSteps(owner: self).isAnsweredByPlayer(thief)
        else { return }
        TrespassAndNames(owner: self).note(
            reporter.reportScriptedTheft(of: object, by: .player), as: "Steal alarm"
        )
    }

    private struct ScriptAlarmSteps {
        let owner: CrimeCoordinator

        /// The player answers for a teammate. Any other NPC does nothing wrong.
        func isAnsweredByPlayer(_ criminal: ReferenceKey) -> Bool {
            criminal == .player || owner.world.isPlayerTeammate(criminal)
        }

        func assault(on actor: ReferenceKey) {
            let world = owner.world
            guard
                let reporter = owner.reporter, owner.reportsPlayerCrimes,
                owner.policedFaction(of: .player) == nil, !isHostile(actor),
                !world.isInKillMove(actor), !sharesSpecialCombat(actor)
            else { return }
            guard !isIgnoredByItsFactions(actor) else {
                if reporter.witnesses.witnesses(of: .player).contains(actor) {
                    turnAngry(actor, owesGold: false)
                }
                return
            }
            owner.struckWithoutKiller.remove(actor)
            owner.assaultedActors.insert(actor)
            owner.sayVictimLine(actor)
            var event = CrimeEvent(
                kind: .assault, perpetrator: .player, victim: actor,
                cell: owner.crimeCell(of: actor)
            )
            event.isScripted = true
            event.hasStoryEvent = world
                .crimeFavourTerms(of: actor, target: nil)?.witnessIsSimple != true
            let outcome = reporter.recordAssault(event, on: actor)
            if owner.countedAssaults.contains(actor) {
                turnAngry(actor, owesGold: outcome.gold > 0)
            }
            TrespassAndNames(owner: owner).note(outcome, as: "Assault alarm")
        }

        func trespass(caughtBy actor: ReferenceKey, criminal: ReferenceKey) {
            guard
                let reporter = owner.reporter, owner.reportsPlayerCrimes,
                isAnsweredByPlayer(criminal)
            else { return }
            // An actor whose record has more copies is charged through the first loaded one.
            let caller = owner.owners.storyActor(sharingBaseOf: actor)
                .map { owner.owners.crimeParty($0, for: .trespass) }
            var event = CrimeEvent(
                kind: .trespass, perpetrator: .player, victim: actor,
                crimeFaction: caller.flatMap { $0.crimeFaction ?? $0.ownersCrimeFaction },
                cell: owner.crimeCell(of: actor), witnessed: true
            )
            event.isScripted = true
            let canWitness = !owner.world.isDead(actor) && !owner.world.isUnconscious(actor)
                && !owner.world.isPlayerTeammate(actor)
            let outcome = reporter.recordAsIs(event, seenBy: CallerWitnesses(
                seeing: reporter.witnesses, caller: canWitness ? actor : nil
            ))
            owner.storyEvents?.reportStoryEvent(
                .trespass(witness: actor, location: nil, crimeGold: outcome.gold)
            )
            TrespassAndNames(owner: owner).note(outcome, as: "Trespass alarm")
        }

        /// A guard attacks because its faction seeks the arrest, not because of its anger.
        private func turnAngry(_ actor: ReferenceKey, owesGold: Bool) {
            guard !owner.isGuard(actor), !owner.world.isDead(actor) else { return }
            owner.alarm.alert(actor, owesGold: owesGold)
            owner.refreshGuardHostility()
        }

        private func isHostile(_ actor: ReferenceKey) -> Bool {
            AlarmSteps(owner: owner).isHostile(
                actor, toward: .player, profile: owner.world.socialProfile(of: actor)
            )
        }

        private func factions(of actor: ReferenceKey) -> ActorFactionState {
            owner.world.factionMemberships(of: actor) ?? ActorFactionState()
        }

        private func sharesSpecialCombat(_ actor: ReferenceKey) -> Bool {
            let player = factions(of: .player)
            return factions(of: actor).joinedFactions.contains {
                player.isMember(of: $0) && owner.owners.flags(of: $0).contains(.specialCombat)
            }
        }

        private func isIgnoredByItsFactions(_ actor: ReferenceKey) -> Bool {
            let own = factions(of: actor)
            if
                own.joinedFactions.contains(where: {
                    owner.owners.flags(of: $0).contains(.doNotReportCrimesAgainstMembers)
                })
            {
                return true
            }
            guard let faction = owner.world.socialProfile(of: actor)?.crimeFaction
            else { return false }
            return owner.doesIgnore(.assault, faction) && !own.isMember(of: faction)
        }
    }
}
