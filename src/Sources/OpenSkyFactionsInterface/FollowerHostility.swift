// Teammates and commanded actors in the test for hostile
// (docs/skyrim/ai/hostility.md#teammates-and-commanded-actors).

public import OpenSkyFormatsESM

/// What the follower rules make of the question whether an actor is hostile to another.
nonisolated public enum FollowerHostility: Equatable, Sendable {
    /// They settle it, and neither the reaction nor the Aggression counts.
    case settled(isHostile: Bool)
    /// The observer's answer about this actor counts: the target, or whom the target follows.
    case answerAbout(ReferenceKey)

    /// - Parameters:
    ///   - leader: Whom an actor follows.
    ///   - fights: The target list of an adult in combat.
    public static func judge(
        _ observer: ReferenceKey,
        toward target: ReferenceKey,
        leader: (ReferenceKey) -> ReferenceKey?,
        fights: (ReferenceKey) -> Set<ReferenceKey>
    ) -> Self {
        guard observer != target else { return .settled(isHostile: false) }
        if let mine = leader(observer) {
            guard target != .player else { return .answerAbout(target) }
            let foes = fights(target)
            return .settled(isHostile: foes.contains(mine) || foes.contains(observer))
        }
        guard var judged = leader(target) else { return .answerAbout(target) }
        // A leader can follow another actor. Two that command each other end the walk.
        var passed: Set<ReferenceKey> = [target]
        while passed.insert(judged).inserted, let next = leader(judged) {
            judged = next
        }
        return judged == observer ? .settled(isHostile: false) : .answerAbout(judged)
    }
}
