// Kill moves: an attack whose idle tree picks a paired idle plays it on the attacker and
// its target. See docs/skyrim/animation/paired-animations.md#kill-moves.

import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface

extension IdleCoordinator {
    /// Plays the paired idle the tree under `action` picks, with `ShouldAttackKill` read
    /// as `kills`. False when an unpaired attack idle wins or no idle passes.
    public func startKillMove(
        _ action: String, attacker: ReferenceKey, target: ReferenceKey, kills: Bool
    ) -> Bool {
        Selection(owner: self).startKillMove(
            action,
            attacker: attacker,
            target: target,
            kills: kills
        )
    }
}
