// An NPC archer's turn between attacks: it rolls its shot chance, then looks at its target.
// The rules live in `NPCArcheryRange`. See docs/skyrim/combat/archery.md#npc-archers.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions

nonisolated extension CombatBehaviorMachine {
    /// An archer still draws at a target it lost sight of this long ago.
    static let shotSightSeconds: Float = 3

    /// Rolls the shot chance once, before the other tests. Nil when no draw starts.
    mutating func shot(
        _ inputs: CombatBehaviorInputs, range: NPCArcheryRange
    ) -> CombatBehaviorStep? {
        let roll = Float(random.percent()) / 100
        guard
            roll < range.shotChance(secondsSinceShot: secondsSinceShot),
            inputs.moves.unseenSeconds <= Self.shotSightSeconds,
            range.reaches(inputs.distanceAhead3D)
        else { return nil }
        return startAttack()
    }

    /// The arrow left: the shot chance grows again from here.
    mutating func loosedShot() {
        secondsSinceShot = 0
    }
}

nonisolated extension CombatBehaviorMachine {
    /// Drops a charge the world refused to start, without ending the fight:
    /// the actor lands in the gap between attacks and decides again from there.
    mutating func abandonCast() {
        guard phase == .casting else { return }
        pendingCast = nil
        enter(.spacing)
    }
}
