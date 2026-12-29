// Which effect entries raise `OnHit`
// (docs/skyrim/magic/spell-hit-events.md#the-effect-event).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

extension ActiveEffectRuntime {
    /// Notes the hit event of an entry that was added to `target`, or renewed on it.
    mutating func noteHit(
        by origin: HeldEffectOrigin, entry: MagicItemEffect, on target: ActorValueHolder
    ) {
        guard
            let caster = origin.caster, caster != target.key, !entry.isFullyResisted,
            origin.effect.effect.data?.flags.contains(.noHitEvent) != true,
            sendsHits(origin.source)
        else { return }
        effectHits.append(EffectHitNote(
            target: target.key, caster: caster, source: origin.source.record,
            weapon: application.weapon, projectile: origin.effect.effect.data?.projectile
        ))
    }

    /// Diseases, addictions, and abilities send none.
    private func sendsHits(_ source: ActiveEffectSource) -> Bool {
        switch source.kind {
        case .perk, .ability, .equipAbility: return false
        case .potion, .ingredient, .spell, .enchantment: break
        }
        return switch sourceCategory(source) {
        case .disease, .addiction: false
        case .poison, .other: true
        }
    }
}
