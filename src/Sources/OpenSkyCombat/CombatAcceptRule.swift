// Whether an actor accepts another one as a target of its group.
// See docs/skyrim/combat/groups.md#who-accepts-a-target.

import OpenSkyActorsInterface
import OpenSkyGameData

/// One actor and one possible target. A target with a leader is judged as its leader, so the
/// facts are those of the leader.
nonisolated struct CombatAcceptFacts: Equatable, Sendable {
    var sharesSpecialCombat = false
    var actorIsPlayer = false
    var targetIsPlayer = false
    var actorIsTeammate = false
    var targetIsTeammate = false
    var actorIsCommanded = false
    var aggression: Float = 1
    var isFrenzied = false
    var targetIsFrenzied = false
    /// The actor is angry with the player.
    var isAngry = false
    var isGuard = false
    /// The actor would attack the player on sight for crimes.
    var attacksForCrimes = false
    var reaction = ActorReaction.neutral
    /// The target fights, is no child, and its group lists the actor or the actor's leader.
    var targetFightsUs = false
}

nonisolated enum CombatAcceptRule {
    static func accepts(_ facts: CombatAcceptFacts) -> Bool {
        if facts.sharesSpecialCombat {
            return true
        }
        let isAmongTeam = facts.actorIsPlayer || facts.actorIsTeammate || facts.targetIsTeammate
        if !facts.targetIsPlayer, isAmongTeam {
            return true
        }
        guard facts.aggression >= 0 else { return false }
        if facts.actorIsCommanded || facts.actorIsTeammate {
            return acceptsWithLeader(facts)
        }
        if facts.isFrenzied {
            return true
        }
        if facts.targetIsPlayer, facts.isAngry || facts.isGuard && facts.attacksForCrimes {
            return true
        }
        return !facts.reaction.isFriendly || facts.targetIsFrenzied
    }

    private static func acceptsWithLeader(_ facts: CombatAcceptFacts) -> Bool {
        guard facts.targetIsPlayer else { return facts.targetFightsUs }
        if facts.actorIsCommanded {
            return facts.isAngry
        }
        return facts.isAngry || facts.attacksForCrimes && facts.aggression > 0
    }
}

extension ActorReaction {
    /// Ally and Friend: a target the observer does not fight back.
    nonisolated var isFriendly: Bool {
        self == .ally || self == .friend
    }
}
