// Restoration experience from healing. UESP "Skyrim:Leveling": Restoration gives "1 base XP
// damage healed by healing spells" and "1 base XP per Magicka used on non-healing spells".
// The effect runtime notes the health it restored; the coordinator reports it.
// See docs/skyrim/progression/skill-advancement.md.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

/// Health one healing effect gave back, already scaled by the effect's skill usage factor.
nonisolated struct MagicHealingUse: Equatable, Sendable {
    let caster: ReferenceKey
    /// The spell that healed: only some records teach.
    let source: ActiveEffectSource
    let skill: Int32
    let amount: Float
}

/// The effect, the spell, and the caster behind a restored value.
nonisolated struct HealingOrigin {
    let effect: ReferenceKey
    let source: ActiveEffectSource?
    let caster: ReferenceKey?
}

nonisolated extension MagicEffectData {
    /// A healing effect: a beneficial value modifier on Health in a magic school. It
    /// earns experience by the health it restores, not by the magicka it costs.
    var isHealing: Bool {
        archetype == .valueModifier
            && relatedActorValue == ActorValueIdentity.index(named: "Health")
            && !flags.contains(.detrimental)
            && ActorValueIdentity.isSkill(index: magicSkill)
    }
}

extension ActiveEffectRuntime {
    /// Restores `amount` of `index` on `target` and notes what a healing effect gave back.
    mutating func restore(
        _ amount: Float,
        at index: Int32,
        on target: ActorValueHolder,
        from origin: HealingOrigin
    ) {
        let before = values.value(at: index, on: target) ?? 0
        values.restore(at: index, by: amount, on: target)
        guard
            let caster = origin.caster, let source = origin.source, source.kind == .spell,
            let data = effects.effect(key: origin.effect)?.effect.data, data.isHealing,
            index == data.relatedActorValue
        else { return }
        let healed = max(0, (values.value(at: index, on: target) ?? before) - before)
        let factor = data.skillUsageMultiplier
        let scaled = healed * (factor.isFinite ? max(0, factor) : 0)
        guard scaled > 0 else { return }
        healing.append(MagicHealingUse(
            caster: caster, source: source, skill: data.magicSkill, amount: scaled
        ))
    }
}
