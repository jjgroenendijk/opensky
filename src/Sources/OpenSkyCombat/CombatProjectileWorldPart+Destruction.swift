// An arrow that strikes a destructible object damages it through the combat world.
// See docs/skyrim/scripting/papyrus-destruction.md#in-the-game.

import OpenSkyFormatsESM
import OpenSkyMagicInterface

extension CombatProjectileWorldPart {
    func flamePasses(_ target: ReferenceKey, from shooter: ReferenceKey) -> Bool {
        shared.world.movement.isGhost(target)
            || (shooter == .player && target == shared.world.playerMount)
    }

    func applyProjectileDestruction(
        _ damage: ObjectHealthDamage, to reference: FormID, by shooter: ReferenceKey
    ) -> Bool {
        guard let key = shared.world.movement.destructibleKey(reference: reference)
        else { return false }
        let amount = damage.total {
            shared.world.magic.holds($0, subject: key, target: shooter)
        }
        return shared.world.movement.damageDestructible(key, amount: amount, by: shooter)
    }
}
