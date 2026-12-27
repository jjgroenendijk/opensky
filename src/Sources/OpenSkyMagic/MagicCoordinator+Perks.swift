// The caster's and the target's perks on each effect a cast spell lands: Mod Spell
// Magnitude, Mod Spell Duration, and Mod Incoming Spell Magnitude. A drunk potion
// takes the first two.
// See docs/skyrim/progression/perk-entry-points.md.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface

extension MagicCoordinator.PerkEffects {
    /// `entries` of `spell`, cast by `caster`, as they land on `target`. A spell the
    /// spell store does not hold lands as authored.
    func perkScaled(
        _ entries: [MagicItemEffect],
        of spell: ReferenceKey,
        caster: ReferenceKey,
        on target: ReferenceKey
    ) -> [MagicItemEffect] {
        guard let subject = spellSubject(spell) else { return entries }
        return perkScaled(entries, spell: subject, caster: caster, on: target)
    }

    /// What a perk condition on the spell `key` reads: the spell as a subject, and the
    /// seam of the functions that test the spell being cast.
    func spellSubject(
        _ key: ReferenceKey
    ) -> (subject: ConditionFormSubject, seams: ConditionContext)? {
        guard
            let spells = coordinator.caster?.spellbook.spells,
            let resolved = spells.spell(key: key)
        else { return nil }
        var seams = ConditionContext()
        seams[resolution: SpellEvaluationResolution.self] =
            SpellEvaluationResolution(spell: resolved)
        return (spells.conditionSubject(of: resolved), seams)
    }

    /// `entries` of `spell` as the player would cast them, for the magic menu: the
    /// caster's perks only, because no target is known yet.
    func perkScaledForMenu(
        _ entries: [MagicItemEffect], of spell: ResolvedSpell
    ) -> [MagicItemEffect] {
        guard let spells = coordinator.caster?.spellbook.spells else { return entries }
        var seams = ConditionContext()
        seams[resolution: SpellEvaluationResolution.self] = SpellEvaluationResolution(spell: spell)
        return perkScaled(
            entries, spell: (spells.conditionSubject(of: spell), seams), caster: .player, on: nil
        )
    }

    /// `entries` of the potion `item` that `drinker` consumes. Catalyst tests the
    /// potion's effect keywords, so the potion binds as the spell subject.
    func perkScaledPotion(
        _ entries: [MagicItemEffect],
        of item: ReferenceKey,
        fromPlugin pluginName: String,
        drinker: ReferenceKey
    ) -> [MagicItemEffect] {
        guard
            let store = coordinator.effects?.effects,
            case let .plugin(plugin, objectID) = item
        else {
            return entries
        }
        let keywords = entries.flatMap { entry in
            store.resolve(entry.effect, fromPlugin: pluginName).map(store.keywordKeys(of:)) ?? []
        }
        var seams = ConditionContext()
        seams[resolution: SpellEvaluationResolution.self] = SpellEvaluationResolution(
            spell: nil,
            potionKeywords: Set(keywords)
        )
        return perkScaled(
            entries,
            spell: (
                ConditionFormSubject(
                    id: ResolvedFormID(plugin: plugin, objectID: objectID),
                    effectKeywords: Set(keywords)
                ),
                seams
            ),
            caster: drinker,
            on: nil
        )
    }

    /// A nil `target` skips Mod Incoming Spell Magnitude, which no potion takes:
    /// the Atronach Stone's unconditioned half would halve every drink.
    private func perkScaled(
        _ entries: [MagicItemEffect],
        spell: (subject: ConditionFormSubject, seams: ConditionContext),
        caster: ReferenceKey,
        on target: ReferenceKey?
    ) -> [MagicItemEffect] {
        let (subject, seams) = spell
        let cast = PerkEvaluationSubjects(owner: caster, target: target ?? caster)
            .binding(.spell, to: subject)
        return entries.map { entry in
            var magnitude = coordinator.world.perkModified(
                entry.magnitude, at: .modSpellMagnitude, on: caster, subjects: cast, seams: seams
            )
            if let target {
                magnitude = coordinator.world.perkModified(
                    magnitude,
                    at: .modIncomingSpellMagnitude,
                    on: target,
                    subjects: PerkEvaluationSubjects(owner: target).binding(.spell, to: subject),
                    seams: seams
                )
            }
            let duration = coordinator.world.perkModified(
                Float(entry.duration), at: .modSpellDuration, on: caster, subjects: cast,
                seams: seams
            )
            return entry.with(magnitude: magnitude, duration: duration)
        }
    }
}
