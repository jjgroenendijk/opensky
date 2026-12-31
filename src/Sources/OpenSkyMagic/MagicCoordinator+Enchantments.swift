// Item enchantments: an equipped item's ENCH profile, a landed hit spending its
// charge, and worn constant effects going on and coming off. Melee and arrows
// share `applyWeaponEnchantment(_:)`. The worn reconcile is idempotent.

import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyWorldState

extension MagicCoordinator.WeaponEnchantments {
    @discardableResult
    public func applyWeaponEnchantment(_ hit: WeaponEnchantmentHit) -> WeaponEnchantmentReport? {
        HitEffects(owner: self).applyWeaponEnchantment(hit)
    }

    /// Takes one use of charge at the launch of a bow's arrow.
    public func payWeaponEnchantment(
        _ profile: ItemEnchantmentProfile, by attacker: ReferenceKey
    ) -> Bool {
        HitEffects(owner: self).payWeaponEnchantment(profile, by: attacker)
    }

    /// Spends one dose of the poison on the striking weapon and applies the poison's
    /// effects to the target, scaled by its resistances like a hostile spell.
    public func applyWeaponPoison(_ hit: WeaponPoisonHit) {
        HitEffects(owner: self).applyWeaponPoison(hit)
    }

    /// Applies `poison` straight to `target`, as a poison the Poisoned perk lets the
    /// player place in a pocket. Returns the timed effects stored, or nil.
    @discardableResult
    public func applyPlacedPoison(
        _ poison: FormID, by caster: ReferenceKey, on target: ReferenceKey
    ) -> Int? {
        HitEffects(owner: self).applyPlacedPoison(poison, by: caster, on: target)
    }
}

/// One poison and the plugin its effects resolve through.
struct PoisonDose {
    let potion: Ingestible
    let id: FormID
    let plugin: String
}

extension MagicCoordinator.WeaponEnchantments {
    /// What the inventory readout shows about the profile cache.
    public var enchantmentCacheReadout: EnchantmentCacheReadout {
        coordinator.enchantingMemory.profiles.readout
    }

    /// One carried item's enchantment, or nil when it has none or the session
    /// has no ENCH index. `holder`'s best copy may carry a made one.
    public func enchantmentProfile(
        of item: FormID, on holder: InventoryHolder? = nil
    ) -> ItemEnchantmentProfile? {
        HitEffects(owner: self).enchantmentProfile(of: item, on: holder)
    }

    /// What `item` has left on `holder`, or nil when it carries no enchantment.
    func enchantmentCharge(
        of item: FormID,
        on holder: ActorValueHolder
    ) -> EnchantmentCharge? {
        guard
            let runtime = coordinator.effects,
            let profile = enchantmentProfile(of: item, on: InventoryHolder(actor: holder))
        else { return nil }
        return EnchantmentLedger(store: runtime.store, inventory: coordinator.world.inventory)
            .charge(of: profile, on: holder)
    }

    /// Brings magic in line after `holder`'s worn set changed: readied spells
    /// leave the hands a worn item holds, then worn enchantments are re-read.
    @discardableResult
    public func equipmentChanged(on holder: InventoryHolder) -> WornEnchantmentReport {
        if
            let caster = coordinator.caster,
            let values = coordinator.world.actorValueHolder(for: holder.key)
        {
            caster.spellbook.releaseHands(wornBy: holder, on: values)
        }
        if holder.key == .player {
            coordinator.playerHands.settle()
        }
        if let values = coordinator.world.actorValueHolder(for: holder.key) {
            coordinator.weaponArchetypes.endWeaponEnhancement(on: values)
            reconcileEquipAbilities(on: values)
        }
        return refreshWornEnchantments(on: holder)
    }

    /// Brings `holder`'s worn constant effects in line with what it wears. An
    /// owner with no actor values, such as a container, changes nothing.
    @discardableResult
    func refreshWornEnchantments(on holder: InventoryHolder) -> WornEnchantmentReport {
        guard
            let equipment = coordinator.world.equipment,
            let values = coordinator.world.actorValueHolder(for: holder.key)
        else { return .none }
        let worn = equipment.equipped(on: holder).compactMap {
            enchantmentProfile(of: $0, on: holder)
        }
        return coordinator.withEffects { runtime in
            WornEnchantmentApplication.reconcile(worn: worn, on: values, using: &runtime)
        } ?? .none
    }

    /// Whether `holder` cannot put on the armour `item`, because its enchantment runs a
    /// one-at-a-time effect and another worn enchantment already runs one
    /// (docs/skyrim/ui/inventory-menu.md#a-second-bound-weapon-enchantment).
    public func refusesWornEnchantment(of item: FormID, on holder: InventoryHolder) -> Bool {
        guard
            let runtime = coordinator.effects,
            let inventory = coordinator.world.inventory,
            inventory.baselines.items.definition(item)?.family == .armor,
            coordinator.world.equipment?.equipped(on: holder).contains(item) != true,
            let profile = enchantmentProfile(of: item, on: holder), profile.isWorn,
            let wearer = coordinator.world.actorValueHolder(for: holder.key)
        else { return false }
        func runsAlone(_ effect: ResolvedMagicEffect?) -> Bool {
            let flags = effect?.effect.data?.flags ?? []
            return flags.contains(.singleInstance) && !flags.contains(.leftOutOfCost)
        }
        let isSingle = profile.parts.contains { part in
            part.entries.contains {
                runsAlone(runtime.effects.resolve($0, fromPlugin: part.plugin))
            }
        }
        guard isSingle else { return false }
        let worn = EnchantmentLedger(store: runtime.store, inventory: inventory)
            .state(of: wearer).allWornSequences
        return runtime.active(on: wearer).contains {
            worn.contains($0.sequence) && runsAlone(runtime.effects.effect(key: $0.effect))
        }
    }

    /// One item's enchantment and charge as words, so every readout agrees.
    /// Without a holder the full charge is reported.
    public func enchantmentLine(of item: FormID, on holder: ActorValueHolder?) -> String? {
        let owner = holder.map(InventoryHolder.init(actor:))
        guard let profile = enchantmentProfile(of: item, on: owner) else { return nil }
        let charge = holder.flatMap { enchantmentCharge(of: item, on: $0) } ?? profile.fullCharge
        let shape = profile.isWorn ? "worn" : (profile.isStaff ? "staff" : "on hit")
        return "\(profile.name) (\(shape)): \(charge.describedLine)"
    }
}

extension MagicCoordinator.WeaponEnchantments {
    /// What a weapon hit applies: its enchantment, its poison, and a placed poison.
    struct HitEffects {
        let owner: MagicCoordinator.WeaponEnchantments
    }
}

extension MagicCoordinator.WeaponEnchantments.HitEffects {
    func applyWeaponEnchantment(_ hit: WeaponEnchantmentHit) -> WeaponEnchantmentReport? {
        let wielder = owner.coordinator.world.actorValueHolder(for: hit.attacker)
        let holders = owner.coordinator.casterBridge.residentHolders(of: hit.targets)
        let inventory = owner.coordinator.world.inventory
        let cost = wielder.map { useCost(of: hit.profile, by: $0) }
        let report = owner.coordinator.withEffects { runtime in
            WeaponEnchantmentApplication.apply(
                hit, owner: wielder, cost: cost, holders: holders, using: &runtime,
                inventory: inventory
            )
        }.flatMap(\.self)
        if let notice = CastNoticeText.notice(after: report, by: hit.attacker) {
            owner.coordinator.pendingCommands
                .append(.notice(owner.coordinator.texts.castNotices[notice]))
        }
        return report
    }

    func payWeaponEnchantment(
        _ profile: ItemEnchantmentProfile, by attacker: ReferenceKey
    ) -> Bool {
        let coordinator = owner.coordinator
        guard
            let wielder = coordinator.world.actorValueHolder(for: attacker),
            let runtime = coordinator.effects
        else { return true }
        let ledger = EnchantmentLedger(store: runtime.store, inventory: coordinator.world.inventory)
        let cost = useCost(of: profile, by: wielder)
        guard ledger.spend(profile, cost: cost, on: wielder) == nil else { return true }
        if attacker == .player {
            coordinator.pendingCommands
                .append(.notice(coordinator.texts.castNotices[.itemOutOfCharge]))
        }
        return false
    }

    /// What one hit takes from the charge: the cost at the wielder's skills, then its
    /// Mod Spell Cost perks (docs/skyrim/magic/item-enchantments.md#charge).
    func useCost(of profile: ItemEnchantmentProfile, by wielder: ActorValueHolder) -> Float {
        let coordinator = owner.coordinator
        let settings = coordinator.rules.spellCost
        let values = coordinator.effects?.values
        let cost = profile.cost { skill in
            settings.enchantmentMultiplier(
                skill: values?.value(at: skill, on: wielder) ?? 0, isPlayer: wielder.key == .player
            )
        }
        var subjects = PerkEvaluationSubjects(owner: wielder.key)
        if
            let store = coordinator.enchantmentStore,
            let enchantment = store.enchantment(key: profile.enchantment)
        {
            subjects = subjects.binding(.spell, to: store.conditionSubject(of: enchantment))
        }
        return max(0, coordinator.world.perkModified(
            cost, at: .modSpellCost, on: wielder.key, subjects: subjects
        ))
    }

    /// Spends one dose of the poison on the striking weapon and applies the poison's
    /// effects to the target, scaled by its resistances like a hostile spell.
    func applyWeaponPoison(_ hit: WeaponPoisonHit) {
        guard
            let weapon = hit.weapon,
            let items = owner.coordinator.world.inventory?.baselines.items,
            let target = owner.coordinator.casterBridge
                .residentHolders(of: [SpellHitTarget(key: hit.target)])[hit.target]
        else { return }
        let plugin = owner.coordinator.pluginName
        guard
            let spent = spendPoisonDose(on: weapon, of: hit.attacker),
            let potion = items.ingestibles[spent.rawValue]
        else { return }
        let landed = owner.coordinator.withEffects { runtime -> Bool in
            runtime.application.weapon = hit.weapon
            defer { runtime.application.weapon = nil }
            _ = MagicCoordinator.PoisonDoses.land(
                PoisonDose(potion: potion, id: spent, plugin: plugin),
                caster: hit.attacker, on: target, using: &runtime
            )
            return runtime.lastApplication.landed > 0
        }
        if landed == true, hit.target == .player {
            owner.coordinator.pendingCommands
                .append(.notice(owner.coordinator.texts.hitNotices[.poisoned]))
        }
    }

    /// Takes one dose off the poison on the attacker's wielded copy of `weapon`, which is
    /// its best copy; the poison goes at 0. The poison that hit delivers, or nil.
    func spendPoisonDose(on weapon: FormID, of attacker: ReferenceKey) -> FormID? {
        guard
            let inventory = owner.coordinator.world.inventory,
            let wielder = owner.coordinator.world.actorValueHolder(for: attacker)
        else { return nil }
        let holder = InventoryHolder(actor: wielder)
        guard let poison = inventory.copies(of: weapon, in: holder).first?.poison else {
            return nil
        }
        let left = poison.doses > 1
            ? WeaponPoison(poison: poison.poison, doses: poison.doses - 1) : nil
        inventory.editCopy(of: weapon, in: holder, where: { _ in true }, { $0.poison = left })
        return poison.poison
    }

    /// Applies `poison` straight to `target`, as a poison the Poisoned perk lets the
    /// player place in a pocket. Returns the timed effects stored, or nil.
    func applyPlacedPoison(
        _ poison: FormID, by caster: ReferenceKey, on target: ReferenceKey
    ) -> Int? {
        guard
            let potion = owner.coordinator.world.inventory?.baselines.items
                .ingestibles[poison.rawValue],
            let holder = owner.coordinator.casterBridge
                .residentHolders(of: [SpellHitTarget(key: target)])[target]
        else { return nil }
        let plugin = owner.coordinator.pluginName
        return owner.coordinator.withEffects { runtime in
            MagicCoordinator.PoisonDoses.land(
                PoisonDose(potion: potion, id: poison, plugin: plugin),
                caster: caster, on: holder, using: &runtime
            )
        }
    }

    /// One carried item's enchantment, or nil when it has none or the session
    /// has no ENCH index. `holder`'s best copy may carry a made one.
    func enchantmentProfile(
        of item: FormID, on holder: InventoryHolder? = nil
    ) -> ItemEnchantmentProfile? {
        if let holder, let made = owner.coordinator.enchantingRecords.madeProfile(
            of: item,
            on: holder
        ) {
            return made
        }
        let store = owner.coordinator.enchantmentStore
        let items = owner.coordinator.world.inventory?.baselines.items
        return owner.coordinator.enchantingMemory.profiles.profile(of: item) { item in
            guard let store, let definition = items?.definition(item) else { return nil }
            return ItemEnchantmentProfile.resolve(definition, using: store)
        }
    }
}
