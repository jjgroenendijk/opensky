// `PapyrusWorldMagicBridge` conformance: spell natives meet active effects, the
// spellbook, and the cast loop. Collaborators are closures. The active-effect
// one is mutating, because the session owns that struct by value.
// See docs/skyrim/scripting/papyrus-spell-natives.md and docs/skyrim/magic/spellcasting.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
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
        return PapyrusSpellState(
            knownSpells: Set(spellbook.known),
            activeEffects: Set(active.map(\.effect)),
            effectKeywords: effectKeywords(of: active.map(\.effect)),
            handSpells: SpellHand.allCases.reduce(into: [:]) { table, hand in
                table[hand] = spellbook.spell(in: hand)
            },
            voicePower: bridge.scriptedState(of: key).form(ScriptedStateName.equippedPower)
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
        let learned = !knowsFromRecord(spell, holder: holder)
            && caster.spellbookAccess.learn(spell, on: holder)
        let started = bridge.natives.magic.carriedSpells?()?.startAdded(spell, on: holder) ?? false
        return learned || started
    }

    /// Whether the record or the race of `actor` gives it `spell`.
    func knowsFromRecord(_ spell: ReferenceKey, on actor: ReferenceKey) -> Bool {
        guard let holder = bridge.actorValues.actorHolder(for: actor) else { return false }
        return knowsFromRecord(spell, holder: holder)
    }

    private func knowsFromRecord(_ spell: ReferenceKey, holder: ActorValueHolder) -> Bool {
        bridge.natives.magic.recordSpells?(holder).contains(spell) == true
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
            let holder = bridge.actorValues.actorHolder(for: actor),
            bridge.natives.magic.carriedSpells?()?.contract(spell, on: holder) == true
        else { return false }
        if
            actor == bridge.playerKey,
            let record = bridge.natives.magic.casterRuntime?()?.spellbookAccess.record(spell)
        {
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
        let spellbook = caster.spellbookAccess
        bridge.natives.magic.carriedSpells?()?.endRemoved(spell, on: holder)
        guard
            !knowsFromRecord(spell, holder: holder),
            spellbook.forget(spell, on: holder) else { return false }
        caster.interruptCasts(of: spell, on: holder)
        if bridge.scriptedState(of: actor).form(ScriptedStateName.equippedPower) == spell {
            bridge.updateScriptedState(of: actor) { $0.clearVoiceSlot() }
        }
        return true
    }

    // MARK: - Readying

    @discardableResult
    public func equipSpell(
        _ spell: ReferenceKey, source: CastingSource, on actor: ReferenceKey
    ) -> Bool {
        guard
            let caster = bridge.natives.magic.casterRuntime?(),
            let holder = bridge.actorValues.actorHolder(for: actor),
            let record = caster.spellbookAccess.record(spell)
        else { return false }
        if caster.spellbookAccess.goesToVoice(record) {
            bridge.updateScriptedState(of: actor) { $0.fillVoiceSlot(power: spell) }
            return true
        }
        let both = caster.spellbookAccess.takesBothHands(record)
        guard let hand = source.hand ?? (both ? .right : nil) else {
            // A one-hand spell in the voice slot: a power leaves, and a shout stays.
            if bridge.scriptedState(of: actor).form(ScriptedStateName.equippedPower) != nil {
                bridge.updateScriptedState(of: actor) { $0.clearVoiceSlot() }
            }
            return true
        }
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
            let record = caster.spellbookAccess.record(spell)
        else { return false }
        let both = caster.spellbookAccess.takesBothHands(record)
        if caster.spellbookAccess.goesToVoice(record) || (source == .voice && !both) {
            bridge.updateScriptedState(of: actor) { $0.clearVoiceSlot() }
            return true
        }
        for hand in both ? SpellHand.allCases : [source.hand].compactMap(\.self) {
            caster.spellbookAccess.unequip(hand, on: holder)
        }
        return true
    }

    // MARK: - Dispelling

    @discardableResult
    public func dispelSpell(_ spell: ReferenceKey, on actor: ReferenceKey) -> Int {
        guard let holder = bridge.actorValues.actorHolder(for: actor) else { return 0 }
        return bridge.natives.magic.dispelEffects?(holder) { $0.source.record == spell } ?? 0
    }

    /// Both hands, the voice, and a script's cast. A power applies at once, so its caster never
    /// holds a spell.
    @discardableResult
    public func interruptCasts(by caster: ReferenceKey) -> Int {
        let voice = (bridge.natives.magic.interruptVoice?(caster) == true ? 1 : 0)
            + (bridge.natives.magic.scriptCasts?()?.interrupt(caster) == true ? 1 : 0)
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

    /// Whether `DispelAllSpells` may remove one effect
    /// (docs/skyrim/scripting/papyrus-spell-natives.md#the-dispel-natives). An unresolved
    /// spell is left alone.
    public static func isDispellable(_ effect: ActiveEffect, spells: SpellStore?) -> Bool {
        guard !effect.isConstant else { return false }
        switch effect.source.kind {
        case .spell:
            return spells?.spell(key: effect.source.record)?.spellType.isCarried == false
        case .potion, .enchantment: return true
        case .ingredient, .perk, .ability, .equipAbility: return false
        }
    }

    // MARK: - Casting

    @discardableResult
    public func castSpell(
        _ spell: ReferenceKey, from source: ReferenceKey, at target: ReferenceKey?,
        blame: ReferenceKey?
    ) -> Bool {
        cast(ScriptedSpellCast(spell: spell, source: source, target: target, blame: blame)) == nil
    }

    /// Nil when the cast started. A session with no caster runtime knows no spell.
    func cast(_ cast: ScriptedSpellCast) -> ScriptedCastRefusal? {
        guard let casts = bridge.natives.magic.scriptCasts?() else { return .unknownSpell }
        return casts.cast(cast)
    }

    /// Takes one `scroll` from an actor who carries one, after its cast.
    func useScroll(_ scroll: ReferenceKey, from source: ReferenceKey) {
        guard
            bridge.actorValues.actorHolder(for: source) != nil,
            let item = bridge.localFormID(of: scroll), let inventory = bridge.ports.inventory,
            inventory.itemCount(item, in: source) ?? 0 > 0
        else { return }
        _ = inventory.removeItem(.form(item), count: 1, from: source, to: nil)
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
