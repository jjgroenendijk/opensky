// A swing that would kill the actor in front can play a paired kill move instead.
// See docs/skyrim/animation/paired-animations.md#kill-moves.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics

extension MeleeCombatRuntime {
    /// The kill-move idles sit beside the attack idles, so only an attack, not a bash,
    /// can start one. The damage is the hit this swing would deal its target.
    func startsKillMove(world: any MeleeCombatWorld) -> Bool {
        guard
            strikeKind == .normal || strikeKind == .power,
            let target = mainStrike(world: world)?.target else { return false }
        let damage = strikeWeapons.reduce(0) {
            $0 + MeleeSwingDamage(owner: self)
                .resolveDamage(on: target, weapon: $1, world: world).applied
        }
        return world.startMeleeKillMove(
            on: target, damage: damage,
            action: KillMoveAttempt.action(hand: strikeHand, power: strikeKind == .power)
        )
    }
}
