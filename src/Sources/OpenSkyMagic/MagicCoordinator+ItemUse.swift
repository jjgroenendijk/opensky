// Magic items and spell lists: consuming a potion or scroll, granting authored spells, and
// dispelling.

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyPhysics
public import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyWorldState

extension MagicCoordinator.ItemUse {
    /// - Returns: how many effects were removed.
    public func dispelEffects(
        on holder: ActorValueHolder, where predicate: (ActiveEffect) -> Bool
    ) -> Int {
        coordinator.withEffects { $0.dispel(on: holder, where: predicate) } ?? 0
    }

    /// Adds and removes the abilities the actor's perks grant. False when no caster or
    /// effect runtime is wired.
    @discardableResult
    public func reconcilePerkAbilities(on holder: ActorValueHolder, perks: any PerkAccess) -> Bool {
        guard let spells = coordinator.caster?.spellbook.spells else { return false }
        return coordinator.withEffects { effects in
            _ = PerkAbilityApplication.reconcile(
                on: holder, perks: perks, spells: spells, using: &effects
            )
        } != nil
    }
}

extension MagicCoordinator.ItemUse {
    /// Consumes `item` from the player and applies it to the player. The menu
    /// and the readout both call this, and show the line of the outcome it returns.
    @discardableResult
    public func consumeMagicItem(_ item: FormID) -> MagicEffectActionOutcome {
        guard coordinator.effects != nil, let inventory = coordinator.world.inventory else {
            return coordinator.recordEffect(.unavailable)
        }
        let name = inventory.baselines.items.definition(item)?.editorID ?? item.description
        do {
            let plugin = coordinator.pluginName
            let outcome = try coordinator.withEffects { runtime in
                try MagicItemConsumption.consume(
                    item,
                    into: &runtime,
                    use: (.player, .player),
                    from: (inventory: inventory, plugin: plugin)
                ) { entries, source in
                    coordinator.perkEffects.perkScaledPotion(
                        entries, of: source, fromPlugin: plugin, drinker: .player
                    )
                }
            }
            if outcome?.kind == .ingredient {
                coordinator.world.playerAteIngredient(item)
            }
            if
                outcome != nil, let sound = inventory.baselines.items.ingestibles[item.rawValue]?
                    .consumeSound
            {
                coordinator.pendingCommands.append(.itemUseSound(sound, actor: .player))
            }
            if let kind = outcome?.kind {
                let flags = inventory.baselines.items.ingestibles[item.rawValue]?.flags
                let stat = ItemUseStats.stat(
                    of: kind,
                    isFood: flags?.contains(.food) == true,
                    isPoison: flags?.contains(.poison) == true
                )
                if let stat, let store = coordinator.effects?.store {
                    store.incrementMiscStat(stat)
                }
            }
            return coordinator.recordEffect(.consumed(item: name, outcome))
        } catch {
            return coordinator.recordEffect(.consumeFailed(
                item: name,
                reason: String(describing: error)
            ))
        }
    }

    /// An actor other than the player eats or drinks one of its own items. It counts for no
    /// statistic, and it teaches no ingredient effect.
    public func feed(_ actor: ReferenceKey, _ item: FormID) -> Bool {
        guard
            let holder = coordinator.world.actorValueHolder(for: actor),
            case let .actor(base) = holder.subject,
            let inventory = coordinator.world.inventory
        else { return false }
        let plugin = coordinator.pluginName
        let outcome = attempt {
            try coordinator.withEffects { runtime in
                try MagicItemConsumption.consume(
                    item, into: &runtime,
                    use: (
                        InventoryHolder(key: actor, owner: .actor(base: base), cell: holder.cell),
                        holder
                    ),
                    from: (inventory: inventory, plugin: plugin)
                ) { entries, source in
                    coordinator.perkEffects.perkScaledPotion(
                        entries, of: source, fromPlugin: plugin, drinker: actor
                    )
                }
            }
        }
        return outcome != nil
    }

    /// Grants `holder`'s authored spell list on first ask, so townsfolk who
    /// never fight write no spellbook into the save.
    public func grantAuthoredSpells(to holder: ActorValueHolder) {
        guard
            let caster = coordinator.caster,
            let spellBaselines = coordinator.spellBaselines,
            let spellPluginName = coordinator.spellPluginName,
            !coordinator.grantedActors.contains(holder.key)
        else { return }
        coordinator.grantedActors.insert(holder.key)
        let roll = spellBaselines.templates.leveling.roll(
            of: holder, frozen: caster.spellbook.store.frozenLeveledRoll(of: holder.key)
        )
        let baseline = spellBaselines.baseline(for: holder.subject, roll: roll)
        caster.spellbook.grant(
            caster.spellbook.resolve(baseline.all, fromPlugin: spellPluginName),
            to: holder
        )
        coordinator.carriedSpells.startRecordSpells(on: holder)
    }

    public func recordSpells(of holder: ActorValueHolder, race: FormID?) -> Set<ReferenceKey> {
        guard
            let caster = coordinator.caster, let baselines = coordinator.spellBaselines,
            let plugin = coordinator.spellPluginName
        else { return [] }
        let roll = baselines.templates.leveling.roll(
            of: holder, frozen: caster.spellbook.store.frozenLeveledRoll(of: holder.key)
        )
        let baseline = baselines.baseline(for: holder.subject, roll: roll)
        var spells = baseline.raceSpells
        if holder.key == .player, let race {
            spells = baselines.raceSpells(of: race, for: MenuRecordData.playerBase)
        }
        return Set(caster.spellbook.resolve(baseline.actorSpells + spells, fromPlugin: plugin))
    }

    /// The player of a new game knows the lists of its `NPC_` record and that record's race.
    public func grantPlayerSpells() {
        coordinator.grantedActors.remove(.player)
        grantAuthoredSpells(to: .player)
    }

    /// `holder` loses the spells, powers, and abilities of `old` and gets those of `new`, but
    /// keeps what the `NPC_` record gives
    /// (docs/skyrim/magic/spellcasting.md#where-spells-come-from).
    public func changeRace(of holder: ActorValueHolder, from old: FormID, to new: FormID) {
        guard
            old != new, let caster = coordinator.caster,
            let baselines = coordinator.spellBaselines, let plugin = coordinator.spellPluginName
        else { return }
        let resolved = { (spells: [FormID]) in
            caster.spellbook.resolve(spells, fromPlugin: plugin)
        }
        let roll: LeveledRoll?
        let base: FormID
        switch holder.subject {
        case .player: (base, roll) = (MenuRecordData.playerBase, nil)
        case let .actor(own):
            base = own
            roll = baselines.templates.leveling.roll(
                of: holder, frozen: caster.spellbook.store.frozenLeveledRoll(of: holder.key)
            )
        case .generated: return
        }
        let rolled = baselines.rolling(roll)
        let kept = Set(resolved(rolled.baseline(for: base).actorSpells))
        for spell in resolved(rolled.raceSpells(of: old, for: base))
            where !kept.contains(spell)
        {
            caster.spellbook.forget(spell, on: holder)
            if caster.spellbook.record(spell)?.spellType.isCarried == true {
                _ = dispelEffects(on: holder) { $0.source.record == spell }
            }
        }
        // An actor that has no spell list yet gets the one of its new race on the first ask.
        if holder.key == .player || coordinator.grantedActors.contains(holder.key) {
            caster.spellbook.grant(resolved(rolled.raceSpells(of: new, for: base)), to: holder)
        }
        coordinator.carriedSpells.startRecordSpells(on: holder, race: new)
        if holder.key == .player {
            coordinator.playerHands.raceChanged(from: old, to: new)
        }
    }

    /// The carried items, in FormID order, that `transform` maps to a value.
    func carriedItems<Value>(_ transform: (ItemDefinitionStore, FormID) -> Value?) -> [Value] {
        guard let inventory = coordinator.world.inventory else { return [] }
        let items = inventory.baselines.items
        return inventory.inventory(of: .player).stacks
            .map(\.item)
            .sorted { $0.rawValue < $1.rawValue }
            .compactMap { transform(items, $0) }
    }

    /// Whether `hand` holds a readied spell, which routes its button to the
    /// cast loop instead of to melee.
    public func hasReadiedSpell(in hand: SpellHand) -> Bool {
        coordinator.caster?.spellbook.state(of: .player).spell(in: hand) != nil
    }
}
