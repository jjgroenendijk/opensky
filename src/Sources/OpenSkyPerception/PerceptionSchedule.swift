// When a pair is checked again, and how far apart its two actors may be.
// See docs/skyrim/ai/detection-schedule.md#how-often-a-pair-is-checked.

import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import simd

nonisolated enum PerceptionSchedule {
    /// The observer itself asks for each of its pairs this often. Its group asks for a far
    /// target less often, which never makes the shortest interval shorter.
    static let ownSeconds: Float = 1
    /// How often a member asks while it fights another NPC, and while it fights the player.
    static let fightingActorSeconds: Float = 0.5
    static let fightingPlayerSeconds: Float = 0.25

    /// The observer stays this near the player, and the target this near the observer.
    static let checkRange: Float = 8192

    /// The shortest interval that anyone asks of a pair of `observer`.
    static func interval(of observer: PerceptionObserver) -> Float {
        switch observer.combatTarget {
        case .none: ownSeconds
        case .some(.player): fightingPlayerSeconds
        case .some: fightingActorSeconds
        }
    }

    static func isInRange(
        observer: SIMD3<Float>, target: SIMD3<Float>, player: SIMD3<Float>?
    ) -> Bool {
        simd_distance(observer, target) <= checkRange
            && player.map { simd_distance(observer, $0) <= checkRange } ?? true
    }
}

extension PerceptionRuntime {
    /// The pairs of `order` that are due now, the longest due first.
    func duePairs() -> [DetectionPairKey] {
        order.filter { stepCount >= max(nextCheck[$0] ?? 0, revealedUntil[$0] ?? 0) }
            .sorted { (nextCheck[$0] ?? 0, $0) < (nextCheck[$1] ?? 0, $1) }
    }
}
