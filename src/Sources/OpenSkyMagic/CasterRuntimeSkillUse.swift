// What casting teaches. Skill uses accrue per effect (<https://ck.uesp.net/wiki/Magic_Effect>),
// so a two-school spell feeds both. The base is the spell's cost before perk discounts;
// a maintained cast reports what it drained that step (UESP Skyrim:Leveling).
// See docs/skyrim/progression/skill-advancement.md and docs/skyrim/magic/spellcasting.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyProgressionInterface

extension CasterRuntime {
    func noteSkillUse(of spell: ResolvedSpell, amount: Float, caster: ActorValueHolder) {
        world?.reportSkillUses(of: spell, amount: amount, caster: caster)
    }

    /// The spell's authored base cost, which is what a cast is worth in skill
    /// uses regardless of what the caster was charged.
    func baseSkillUseAmount(of spell: ResolvedSpell) -> Float {
        Float(spell.cost.cost)
    }
}

nonisolated extension ResolvedSpell {
    /// A staff and a scroll give no skill experience
    /// (docs/skyrim/magic/spellcasting.md#the-cast).
    var teachesSkills: Bool {
        if case .spell = record { true } else { false }
    }
}

extension CasterWorld {
    /// Reports one cast's skill uses, one per effect that names a magic skill.
    ///
    /// - Parameters:
    ///   - amount: the magicka the use is measured in — the spell's authored
    ///     base cost for a fire-and-forget cast, the magicka drained for one
    ///     step of a maintained one.
    func reportSkillUses(of spell: ResolvedSpell, amount: Float, caster: ActorValueHolder) {
        guard amount.isFinite, amount > 0, spell.teachesSkills else { return }
        for entry in spell.effects {
            // A healing effect reports the health it restores instead (`MagicHealingUse`).
            guard
                let data = entry.effect?.effect.data, !data.isHealing,
                ActorValueIdentity.isSkill(index: data.magicSkill) else { continue }
            let multiplier = data.skillUsageMultiplier.isFinite
                ? max(0, data.skillUsageMultiplier) : 0
            guard multiplier > 0 else { continue }
            reportSkillUse(SkillUseEvent(
                actor: caster.key,
                action: .spellEffect(skill: data.magicSkill),
                amount: amount * multiplier,
                object: spell.id
            ))
        }
    }
}
