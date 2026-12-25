// Hostility of and toward the actors somebody leads
// (docs/skyrim/ai/hostility.md#teammates-and-commanded-actors).

import OpenSkyFactionsInterface
import OpenSkyFormatsESM

extension FactionCoordinator {
    /// Whether `observer` is hostile to `target`, where `answer` is its reaction to it.
    func isHostile(
        _ answer: HostilityPairAnswer, of observer: ReferenceKey, toward target: ReferenceKey
    ) -> Bool {
        let judged = FollowerHostility.judge(
            observer, toward: target,
            leader: { leader(of: $0) }, fights: { adultCombatTarget(of: $0) }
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

    /// Nil also when the commander is not loaded: the actor is then judged as any other.
    func leader(of key: ReferenceKey) -> ReferenceKey? {
        guard playerBond(of: key) == nil else { return .player }
        return world.commander(of: key).flatMap {
            world.actorValueHolder(for: $0) == nil ? nil : $0
        }
    }

    /// Whom `key` fights. Nil out of combat, and for a child.
    func adultCombatTarget(of key: ReferenceKey) -> ReferenceKey? {
        world.combatTarget(of: key).flatMap { world.isChild(key) ? nil : $0 }
    }
}
