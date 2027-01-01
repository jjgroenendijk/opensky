// The session side of carried effects: when abilities and diseases start and end, the
// entry lookup the per-second condition check reads, and the modifier rebuild for actors
// whose effects came back from a save.
// See docs/skyrim/magic/active-effects.md and docs/skyrim/magic/spellcasting.md.

import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyWorldState

extension MagicCoordinator.CarriedSpells: CarriedSpellControl {
    @discardableResult
    public func startAdded(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool {
        guard start([spell], on: holder) else { return false }
        if type(of: spell) == .disease {
            coordinator.storyEvents?.reportStoryEvent(
                .diseaseAdded(StoryEventData.form(of: spell), actor: holder.key)
            )
        }
        return true
    }

    @discardableResult
    public func contract(_ disease: ReferenceKey, on holder: ActorValueHolder) -> Bool {
        type(of: disease) == .disease && start([disease], on: holder)
    }

    public func endRemoved(_ spell: ReferenceKey, on holder: ActorValueHolder) {
        guard let type = type(of: spell), type.isCarried else { return }
        coordinator.withEffects { runtime in
            _ = runtime.dispel(on: holder) { $0.source.record == spell }
        }
        if type == .disease {
            coordinator.storyEvents?.reportStoryEvent(
                .diseaseRemoved(StoryEventData.form(of: spell))
            )
        }
    }

    public func startRecordSpells(on holder: ActorValueHolder) {
        startRecordSpells(on: holder, race: coordinator.world.playerRace)
    }

    /// `race` is the player's race; any other actor keeps the race of its record.
    func startRecordSpells(on holder: ActorValueHolder, race: FormID?) {
        let spells = coordinator.itemUse.recordSpells(of: holder, race: race)
            .union(coordinator.world.aliasSpells(of: holder.key))
        start(Array(spells), on: holder)
    }

    private func type(of spell: ReferenceKey) -> SpellType? {
        coordinator.caster?.spellbook.record(spell)?.spellType
    }

    @discardableResult
    private func start(_ spells: [ReferenceKey], on holder: ActorValueHolder) -> Bool {
        guard let spellbook = coordinator.caster?.spellbook else { return false }
        let stored = coordinator.withEffects { runtime in
            CarriedSpellApplication.start(
                spells.compactMap(spellbook.record), on: holder, using: &runtime
            )
        }
        return (stored ?? 0) > 0
    }

    /// Follows which bodies are loaded. A new one starts the spells of its record; every
    /// effect of an actor that left ends. A dead body that is still loaded changes nothing.
    private func followBodies(_ holders: [ActorValueHolder]) {
        for holder in holders where coordinator.carriedBodies[holder.key] == nil {
            coordinator.carriedBodies[holder.key] = holder
            startRecordSpells(on: holder)
        }
        guard coordinator.carriedBodies.count > holders.count else { return }
        let living = Set(holders.map(\.key))
        for key in coordinator.carriedBodies.keys.sorted() where !living.contains(key) {
            guard
                coordinator.world.actorValueHolder(for: key) == nil,
                let holder = coordinator.carriedBodies.removeValue(forKey: key)
            else { continue }
            coordinator.withEffects { runtime in
                _ = runtime.dispel(on: holder) { _ in true }
            }
        }
    }

    /// Follows the loaded bodies, and rebuilds the modifiers of actors that came back from
    /// a save.
    func maintainCarriedEffects(delta: Float) {
        guard delta.isFinite, delta > 0 else { return }
        let holders = coordinator.world.regeneratingHolders()
        rebuildLoadedModifiers(over: holders)
        coordinator.wardShields.recoverWards(delta: delta, over: holders)
        followBodies(holders)
    }

    /// Marks every actor other than the player that a load gave timed effects.
    /// `AVOV` keeps no temporary modifier, and an NPC has no holder until its
    /// cell streams in, so each one is rebuilt when it next becomes resident.
    func noteEffectsRestored() {
        coordinator.carriedBodies = [:]
        guard let store = coordinator.effects?.store else { return }
        coordinator.pendingModifierRebuild = Set(store.sortedDirtyKeys().filter { key in
            key != .player && store.component(ActiveEffectState.self, for: key)?.isEmpty == false
        })
        coordinator.withEffects { $0.reestablishModifiers(on: .player) }
        coordinator.archetypeActions.showLoaded(on: .player)
        coordinator.summonCommands.restoreBonds()
    }

    private func rebuildLoadedModifiers(over holders: [ActorValueHolder]) {
        guard !coordinator.pendingModifierRebuild.isEmpty else { return }
        for holder in holders where coordinator.pendingModifierRebuild.contains(holder.key) {
            coordinator.pendingModifierRebuild.remove(holder.key)
            coordinator.withEffects { $0.reestablishModifiers(on: holder) }
            coordinator.archetypeActions.showLoaded(on: holder)
        }
    }

    // MARK: - Entry conditions

    /// The `CTDA` list of the entry `effect` came from, read again from its source.
    func entryConditions(of effect: ActiveEffect) -> ConditionList? {
        guard let entries = sourceEntries(of: effect.source) else {
            return itemConditions(of: effect)
        }
        return entries.first { $0.effect?.id == effect.effect.resolvedID }?.item.conditions
    }

    private func itemConditions(of effect: ActiveEffect) -> ConditionList? {
        guard
            [.potion, .ingredient].contains(effect.source.kind),
            let effects = coordinator.effects?.effects,
            let item = effects.loadOrderFormID(effect.source.record)
        else { return nil }
        return coordinator.itemStore?.magicItemUse(item)?.effects.first {
            effects.resolve($0, fromPlugin: coordinator.pluginName)?.key == effect.effect
        }?.conditions
    }

    /// The resolved effect list of a source record, where this session knows it.
    private func sourceEntries(of source: ActiveEffectSource) -> [ResolvedSpellEffect]? {
        guard let id = source.record.resolvedID else { return nil }
        switch source.kind {
        case .spell, .perk, .ability, .equipAbility:
            return coordinator.caster?.spellbook.spells.spell(id)?.effects
        case .enchantment:
            return coordinator.enchantmentStore?.enchantment(id)?.effects
        case .potion, .ingredient:
            return nil
        }
    }
}

nonisolated extension ReferenceKey {
    /// The record a plugin key names, or nil for a placed or generated key.
    var resolvedID: ResolvedFormID? {
        guard case let .plugin(plugin, objectID) = self else { return nil }
        return ResolvedFormID(plugin: plugin, objectID: objectID)
    }
}
