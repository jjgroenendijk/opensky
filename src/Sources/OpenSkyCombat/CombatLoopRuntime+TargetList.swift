// Whether the player is on a fighter's target list.
// See docs/skyrim/combat/loop.md#who-is-on-the-target-list.

import OpenSkyCombatInterface
import OpenSkyFormatsESM

extension CombatLoopRuntime {
    /// The actor fights `target` from now on. A new target ends its move under way.
    func setTarget(_ target: ReferenceKey, of key: ReferenceKey) {
        let old = targets[key]
        guard old != target else { return }
        if old != nil {
            behaviors[key]?.changeTarget()
        }
        targets[key] = target
    }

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
