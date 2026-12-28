// Hostility of and toward the actors somebody leads
// (docs/skyrim/ai/hostility.md#teammates-and-commanded-actors).

import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension FactionCoordinator {
    /// Whether `observer` is hostile to `target`, where `answer` is its reaction to it.
    func isHostile(
        _ answer: HostilityPairAnswer, of observer: ReferenceKey, toward target: ReferenceKey
    ) -> Bool {
        let judged = FollowerHostility.judge(
            observer, toward: target,
            leader: { leader(of: $0) }, fights: { adultCombatTargets(of: $0) }
        )
        switch judged {
        case let .settled(isHostile):
            return isHostile
        case let .answerAbout(other):
            let counted = other == target ? answer : pairAnswer(of: observer, toward: other)
            return counted
                .map { decision($0, of: observer, toward: other).isHostile } ?? false
        }
    }

    /// How somebody leads `key`: the player as its follower first, then by a spell.
    func followerBond(of key: ReferenceKey) -> FollowerBond? {
        if isTeammate(key) {
            return .teammate
        }
        return leader(of: key) == nil ? nil : .commanded
    }

    private func isTeammate(_ key: ReferenceKey) -> Bool {
        store.component(ScriptedReferenceState.self, for: key)?
            .flag(ScriptedStateName.playerTeammate) == true
    }

    func isAttackedOnSight(_ key: ReferenceKey) -> Bool {
        store.component(ScriptedReferenceState.self, for: key)?
            .flag(ScriptedStateName.attackedOnSight) == true
    }

    /// Nil also when the commander is not loaded: the actor is then judged as any other.
    func leader(of key: ReferenceKey) -> ReferenceKey? {
        guard !isTeammate(key) else { return .player }
        return world.commander(of: key).flatMap {
            world.actorValueHolder(for: $0) == nil ? nil : $0
        }
    }

    /// The target list of `key`. Empty out of combat, and for a child.
    func adultCombatTargets(of key: ReferenceKey) -> Set<ReferenceKey> {
        world.isChild(key) ? [] : world.combatTargets(of: key)
    }

    /// Whether the player's target list holds `key` or its leader.
    func isPlayersTarget(_ key: ReferenceKey) -> Bool {
        let foes = adultCombatTargets(of: .player)
        return foes.contains(key) || leader(of: key).map(foes.contains) == true
    }
}
