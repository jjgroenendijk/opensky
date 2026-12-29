// An NPC archer's turn between attacks: it rolls its shot chance, and holds the full draw
// for its style's time.
// The rules live in `NPCArcheryRange`. See docs/skyrim/combat/archery.md#npc-archers.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions

nonisolated extension CombatBehaviorMachine {
    /// Rolls the shot chance once. Nil when it fails.
    mutating func shot(
        _ inputs: CombatBehaviorInputs, range: NPCArcheryRange
    ) -> CombatBehaviorStep? {
        let roll = Float(random.percent()) / 100
        guard roll < range.shotChance(secondsSinceShot: secondsSinceShot)
        else { return nil }
        let unit = Float(random.percent()) / 100
        drawHold = range.hold(distance: inputs.distance, unit: unit)
        return startAttack()
    }

    /// The windup of a bow attack lasts the draw plus the hold at full draw.
    var windupSeconds: Float {
        settings.windupSeconds + drawHold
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
