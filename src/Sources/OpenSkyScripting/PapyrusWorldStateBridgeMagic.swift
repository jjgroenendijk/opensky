// `PapyrusWorldMagicBridge` conformance: spell natives meet active effects, the
// spellbook, and the cast loop. Collaborators are closures. The active-effect
// one is mutating, because the session owns that struct by value.
// See docs/skyrim/scripting/papyrus-spell-natives.md and docs/skyrim/magic/spellcasting.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState
import simd

extension PapyrusWorldStateBridge.SpellEffects {
    // MARK: - Reading

    public func spellState(for key: ReferenceKey) -> PapyrusSpellState? {
        guard
            let caster = bridge.natives.magic.casterRuntime?(),
            let holder = bridge.actorValues.actorHolder(for: key)
        else { return nil }
        let spellbook = caster.spellbookAccess.state(of: holder)
        let effects = bridge.worldState.component(ActiveEffectState.self, for: key)
        let active = effects?.effects ?? []
        let potential = MagicEffectReach.potentialEffects(
            known: spellbook.known,
            sources: active.map(\.source.record),
            record: caster.spellbookAccess.record
        )
        return PapyrusSpellState(
            knownSpells: Set(spellbook.known),
            activeEffects: Set(active.map(\.effect)),
            effectKeywords: effectKeywords(of: active.map(\.effect) + potential),
            handSpells: SpellHand.allCases.reduce(into: [:]) { table, hand in
                table[hand] = spellbook.spell(in: hand)
            },
            potentialEffects: potential
        )
    }

    // MARK: - Knowing

    @discardableResult
    public func addSpell(_ spell: ReferenceKey, to actor: ReferenceKey) -> Bool {
        guard
            let caster = bridge.natives.magic.casterRuntime?(),
            let holder = bridge.actorValues.actorHolder(for: actor)
        else {
            return false
        }
        // `AddSpell` shows no contracted notice, also for a disease
        // (docs/skyrim/magic/diseases.md).
        return caster.spellbookAccess.learn(spell, on: holder)
    }

    /// Whether `spell` is a Disease spell.
    public func isDisease(_ spell: ReferenceKey) -> Bool {
        bridge.natives.magic.casterRuntime?()?.spellbookAccess.spells.spell(key: spell)?
            .spellType == .disease
    }

    /// Gives `actor` the disease. The player also gets the notice and the "Diseases
    /// Contracted" statistic. False when `actor` already has it. See docs/skyrim/magic/diseases.md.
    @discardableResult
    public func contractDisease(_ spell: ReferenceKey, on actor: ReferenceKey) -> Bool {
        guard
            let caster = bridge.natives.magic.casterRuntime?(),
            let holder = bridge.actorValues.actorHolder(for: actor),
            caster.spellbookAccess.learn(spell, on: holder)
        else { return false }
        if actor == bridge.playerKey, let record = caster.spellbookAccess.spells.spell(key: spell) {
            bridge.ports.presenter?.postWorldNotice(.diseaseContracted(name: record.displayName))
            _ = bridge.roles.quests.incrementStat("Diseases Contracted", by: 1)
        }
        return true
    }

    @discardableResult
    public func removeSpell(_ spell: ReferenceKey, from actor: ReferenceKey) -> Bool {
        guard
            let caster = bridge.natives.magic.casterRuntime?(),
            let holder = bridge.actorValues.actorHolder(for: actor)
        else {
            return false
        }
        return caster.spellbookAccess.forget(spell, on: holder)
    }

    // MARK: - Readying

    @discardableResult
    public func equipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool {
        guard
            let caster = bridge.natives.magic.casterRuntime?(),
            let holder = bridge.actorValues.actorHolder(for: actor),
            let hand = source.hand
        else { return false }
        // "If the calling actor does not have akSpell, it will be given to
        // them." (<https://ck.uesp.net/wiki/EquipSpell_-_Actor>) The learn is
        // therefore part of the equip rather than a caller's responsibility.
        caster.spellbookAccess.learn(spell, on: holder)
        let inventory = bridge.natives.magic.inventoryHolder?(actor)
        return attempt {
            try caster.spellbookAccess.equip(spell, in: hand, on: holder, inventory: inventory)
        } != nil
    }

    @discardableResult
    public func unequipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool {
        guard
            let caster = bridge.natives.magic.casterRuntime?(),
            let holder = bridge.actorValues.actorHolder(for: actor),
            let hand = source.hand,
            caster.spellbookAccess.state(of: holder).spell(in: hand) == spell
        else { return false }
        return caster.spellbookAccess.unequip(hand, on: holder) != nil
    }

    // MARK: - Dispelling

    @discardableResult
    public func dispelSpell(_ spell: ReferenceKey, on actor: ReferenceKey) -> Int {
        guard let holder = bridge.actorValues.actorHolder(for: actor) else { return 0 }
        return bridge.natives.magic.dispelEffects?(holder) { $0.source.record == spell } ?? 0
    }

    /// Both hands and the voice. A power applies at once, so its caster never holds a spell.
    @discardableResult
    public func interruptCasts(by caster: ReferenceKey) -> Int {
        let voice = bridge.natives.magic.interruptVoice?(caster) == true ? 1 : 0
        guard
            let holder = bridge.actorValues.actorHolder(for: caster),
            let runtime = bridge.natives.magic.casterRuntime?()
        else { return voice }
        return runtime.interruptCasts(on: holder) + voice
    }

    @discardableResult
    public func dispelAllSpells(on actor: ReferenceKey) -> Int {
        guard let holder = bridge.actorValues.actorHolder(for: actor) else { return 0 }
        let spells = bridge.natives.magic.casterRuntime?()?.spellbookAccess.spells
        return bridge.natives.magic.dispelEffects?(holder) { effect in
            Self.isDispellable(effect, spells: spells)
        } ?? 0
    }

    /// Whether `DispelAllSpells` may remove one effect. It spares abilities,
    /// diseases, worn or constant enchantments, and addictions
    /// (<https://ck.uesp.net/wiki/DispelAllSpells_-_Actor>). An unresolved source
    /// record is left alone.
    public static func isDispellable(_ effect: ActiveEffect, spells: SpellStore?) -> Bool {
        guard
            effect.source.kind == .spell, !effect.isConstant,
            let record = spells?.spell(key: effect.source.record) else { return false }
        switch record.spellType {
        case .ability, .disease, .addiction: return false
        default: return true
        }
    }

    // MARK: - Casting

    @discardableResult
    public func castSpell(
        _ spell: ReferenceKey, from source: ReferenceKey, at target: ReferenceKey?,
        blame: ReferenceKey?
    ) -> Bool {
        let blamed = blame.flatMap(bridge.actorValues.actorHolder(for:))
        guard
            let caster = bridge.natives.magic.casterRuntime?(),
            let record = caster.spellbookAccess.record(spell),
            let holder = bridge.actorValues.actorHolder(for: source) ?? blamed
        else { return false }
        guard
            let target,
            target != source,
            record.data?.delivery != .selfTarget
        else {
            _ = caster.apply(record, caster: holder)
            return true
        }
        return castAtNamedTarget(record, caster: blamed ?? holder, target: target)
    }

    /// Applies a cast whose script named the target. It skips the aim ray and hands
    /// the payload to `SpellHitApplying` with the named actor as the only target
    /// (<https://ck.uesp.net/wiki/Cast_-_Spell>). No area sweep, since no impact
    /// position is known.
    private func castAtNamedTarget(
        _ record: ResolvedSpell,
        caster holder: ActorValueHolder,
        target: ReferenceKey
    ) -> Bool {
        guard let apply = bridge.natives.magic.applySpellHit else { return false }
        let payload = record.payload(caster: holder.key)
        _ = apply(SpellHit(
            payload: payload,
            targets: [SpellHitTarget(key: target)]
        ))
        return true
    }

    /// Every keyword the MGEFs behind `effects` carry, resolved once.
    private func effectKeywords(of effects: some Sequence<ReferenceKey>) -> Set<ReferenceKey> {
        guard let store = bridge.stores.magicEffectStore else { return [] }
        return Set(effects).reduce(into: []) { keywords, effect in
            guard let record = store.effect(key: effect) else { return }
            keywords.formUnion(store.keywordKeys(of: record))
        }
    }
}

extension PapyrusWorldStateBridge.SpellEffects: PapyrusWorldMagicBridge {}
