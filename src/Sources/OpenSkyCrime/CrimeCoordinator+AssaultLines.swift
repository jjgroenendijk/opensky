// Who says something about a blow: the victim, and at most two of those that saw it.
// See docs/skyrim/crime/violent-crimes.md#what-it-does.

import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsESM

extension CrimeCoordinator {
    /// The victim speaks at the blow itself, whether it detects the attacker or not.
    func sayVictimLine(_ victim: ReferenceKey) {
        guard
            victim != .player, !world.isDead(victim),
            world.socialProfile(of: victim)?.crimeFaction != nil
        else { return }
        pendingCommands.append(.sayTopic(AssaultLines.reported, by: victim))
    }

    /// The witnesses of the player's assault that `event` holds.
    func sayWitnessLines(about event: CrimeEvent) {
        guard
            event.kind == .assault, event.perpetrator == .player, let victim = event.victim,
            let reporter
        else { return }
        let lines = reporter.witnesses.witnesses(of: .player).lazy
            .filter { $0 != victim && self.cares($0, aboutCrimeAgainst: victim) }
            .compactMap { witness in self.line(of: witness).map { (witness, $0) } }
            .prefix(AssaultLines.limit)
        for (witness, subtype) in lines {
            pendingCommands.append(.sayTopic(subtype, by: witness))
        }
    }

    /// Nil for a witness that says nothing.
    private func line(of witness: ReferenceKey) -> String? {
        guard
            !world.isDead(witness), !world.isInCombat(witness),
            let profile = world.socialProfile(of: witness), let faction = profile.crimeFaction
        else { return nil }
        if doesIgnore(.assault, faction) {
            return AssaultLines.ignored
        }
        // An enemy that is no guard starts to fight instead.
        let fights = policedFaction(of: witness) == nil
            && AlarmSteps(owner: self).isHostile(witness, toward: .player, profile: profile)
        return fights ? nil : AssaultLines.reported
    }
}

private enum AssaultLines {
    static let reported = "ASSA"
    static let ignored = "ASNC"
    /// Witnesses that speak for one crime.
    static let limit = 2
}
