// Whether the player is on a fighter's target list.
// See docs/skyrim/combat/loop.md#who-is-on-the-target-list.

import OpenSkyCombatInterface
import OpenSkyFormatsESM

extension CombatLoopRuntime {
    /// The player joins the list by detection, a blow, a joined fight, or a direct start of
    /// combat, and stays on it while the fight lasts.
    func listsPlayer(
        _ key: ReferenceKey, player: ReferenceKey, world: any CombatLoopWorld
    ) -> Bool {
        if isSentAtPlayer(key) || world.combatAwareness(of: key, toward: player).isDetected {
            playerListers.insert(key)
        }
        return playerListers.contains(key)
    }

    /// Whether a fight without a target ends now. A running attack or stagger ends first.
    func mayEndFight(_ key: ReferenceKey) -> Bool {
        guard let phase = behaviors[key]?.phase else { return false }
        return phase.isEngaged && !phase.isAttacking && phase != .staggered
    }
}
