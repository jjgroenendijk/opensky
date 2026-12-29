// Which target of its group's list a fighter chooses.
// See docs/skyrim/combat/loop.md#which-target-an-actor-chooses.

import OpenSkyFormatsESM

/// One listed target as one fighter sees it.
nonisolated struct CombatTargetOption: Equatable, Sendable {
    let key: ReferenceKey
    /// Not in another encounter zone, no child for a teammate, and not down.
    var isAllowed = true
    /// The group has it detected.
    var isDetected = false
    var isCurrent = false
    /// The fighter's own sight of it, from a record that is at most 2 s old.
    var isSeen = false
    var isInViewCone = false
    /// Out of sight now, but in sight during the last 2 s.
    var wasJustSeen = false
    /// Both fight in melee, or both do not.
    var fightsAlike = false
    var distance: Float = 0
    /// In another cell or worldspace.
    var isElsewhere = false
    var isOutsideArea = false
    /// In a place that is not loaded, for a fighter that is not persistent.
    var isOutOfReach = false
    var isDead = false
    var isFleeing = false
    /// The age of the group's last known position. Infinite for one never seen.
    var lastKnownAge = Float.infinity
    /// When the target was listed, on the step clock.
    var listedAt: Double = 0

    var score: Float {
        var points: Float = 0
        if isSeen || isCurrent && wasJustSeen {
            points += Self.sightPoints
        }
        if isSeen, isInViewCone {
            points += Self.smallPoints
        }
        points += isCurrent ? Self.smallPoints : 0
        points += fightsAlike ? Self.smallPoints : 0
        let away = isElsewhere ? (isCurrent ? 0 : Self.farthest) : min(distance, Self.farthest)
        points += Self.sightPoints * (1 - away / Self.farthest)
        points -= isOutsideArea ? Self.areaPenalty : 0
        points -= isOutOfReach ? Self.reachPenalty : 0
        points -= isDead ? Self.weakPenalty : 0
        points -= isFleeing ? Self.weakPenalty : 0
        return points
    }

    private static let sightPoints: Float = 1000
    private static let smallPoints: Float = 100
    private static let farthest: Float = 2048
    private static let areaPenalty: Float = 2000
    private static let reachPenalty: Float = 2500
    private static let weakPenalty: Float = 500
}

nonisolated enum CombatTargetChoice {
    /// A choice that kept the target holds for the first time, one that changed it for the
    /// second.
    static let keptSeconds: Float = 1
    static let changedSeconds: Float = 3
    /// The combat area counts only below this longest range.
    static let areaRange: Float = 1024
    /// A current target that went out of sight this recently still counts as seen.
    static let justSeenSeconds: Float = 2

    /// The chosen target, or nil when none is allowed. Options come in list order.
    static func pick(among options: [CombatTargetOption]) -> ReferenceKey? {
        let allowed = options.filter(\.isAllowed)
        guard allowed.count > 1 else { return allowed.first?.key }
        let detected = allowed.filter(\.isDetected)
        guard detected.isEmpty else {
            return first(of: detected) { $0.score > $1.score }?.key
        }
        return first(of: allowed) { one, other in
            if one.lastKnownAge != other.lastKnownAge {
                return one.lastKnownAge < other.lastKnownAge
            }
            return one.lastKnownAge == .infinity && one.listedAt > other.listedAt
        }?.key
    }

    /// The best option; the first in the list wins a tie.
    private static func first(
        of options: [CombatTargetOption], beats: (CombatTargetOption, CombatTargetOption) -> Bool
    ) -> CombatTargetOption? {
        options.dropFirst().reduce(options.first) { best, option in
            guard let best else { return option }
            return beats(option, best) ? option : best
        }
    }
}
