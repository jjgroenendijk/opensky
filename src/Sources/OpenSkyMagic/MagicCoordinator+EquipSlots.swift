// What an item in a casting slot gives while it is there: each effect's equip ability,
// and on a readied enchanted weapon the main effect's enchant shader and art. See
// docs/skyrim/formats/magic-records.md#mgef-data.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface

extension MagicCoordinator.WeaponEnchantments {
    /// Matches equip abilities for the player and every caster, and each resident's weapon
    /// look. An actor whose slots did not change since the last frame costs one compare.
    func advanceEquipSlots(playerWeaponsDrawn: Bool?) {
        let actors = Set([ReferenceKey.player] + (coordinator.caster?.castingActors ?? []))
        for key in actors.sorted() {
            guard let holder = coordinator.world.actorValueHolder(for: key) else { continue }
            let slots = slotKeys(of: holder)
            if coordinator.castingState.equipSlots[key] != slots {
                reconcileEquipAbilities(on: holder)
            }
        }
        applyOutfits(of: coordinator.world.residentActorKeys())
        let residents = Set([ReferenceKey.player] + coordinator.world.residentActorKeys())
            .union(coordinator.castingState.weaponEnchantVisuals.keys)
        for key in residents.sorted() {
            let drawn = key == .player
                ? playerWeaponsDrawn == true : coordinator.world.weaponsDrawn(of: key)
            showWeaponEnchants(drawn ? weaponEnchantVisuals(of: key) : [], on: key)
        }
    }

    /// Puts on the worn enchantments of each actor that just loaded: the game equips an
    /// outfit when it sets up the actor's inventory (docs/skyrim/magic/item-enchantments.md).
    private func applyOutfits(of loaded: [ReferenceKey]) {
        coordinator.castingState.outfitted.formIntersection(loaded)
        for key in loaded where !coordinator.castingState.outfitted.contains(key) {
            guard let holder = coordinator.world.actorValueHolder(for: key) else { continue }
            coordinator.castingState.outfitted.insert(key)
            refreshWornEnchantments(on: InventoryHolder(actor: holder))
        }
    }

    /// Casts and dispels `holder`'s equip abilities to match its casting slots.
    func reconcileEquipAbilities(on holder: ActorValueHolder) {
        guard let spells = coordinator.caster?.spellbook.spells else { return }
        coordinator.castingState.equipSlots[holder.key] = slotKeys(of: holder)
        let slotted = slottedEffects(of: holder)
        coordinator.withEffects { runtime in
            EquipAbilityApplication.reconcile(
                slotted: slotted, on: holder, spells: spells, using: &runtime
            )
        }
    }

    /// The spells in the hands, and the equipped items with a cast enchantment. A power in the
    /// voice slot grants no equip ability.
    private func slotKeys(of holder: ActorValueHolder) -> [ReferenceKey] {
        slottedSpells(of: holder) + castItems(of: holder).map(\.enchantment)
    }

    private func slottedSpells(of holder: ActorValueHolder) -> [ReferenceKey] {
        SpellHand.allCases.compactMap {
            coordinator.caster?.spellbook.state(of: holder).spell(in: $0)
        }
    }

    private func castItems(of holder: ActorValueHolder) -> [ItemEnchantmentProfile] {
        let owner = InventoryHolder(actor: holder)
        return (coordinator.world.equipment?.equipped(on: owner) ?? []).compactMap {
            enchantmentProfile(of: $0, on: owner)
        }.filter { !$0.isWorn }
    }

    private func slottedEffects(of holder: ActorValueHolder) -> [ResolvedMagicEffect] {
        let spells = coordinator.caster?.spellbook.spells
        let slotted = slottedSpells(of: holder).compactMap { spells?.spell(key: $0) }
            .flatMap { $0.effects.compactMap(\.effect) }
        let items = castItems(of: holder).flatMap(resolvedEffects).compactMap(\.effect)
        return slotted + items
    }

    private func resolvedEffects(of profile: ItemEnchantmentProfile) -> [ResolvedSpellEffect] {
        guard let store = coordinator.effects?.effects else { return [] }
        return profile.parts.flatMap {
            store.resolvedEffects(
                $0.entries,
                fromPlugin: $0.plugin,
                castingType: profile.castingType
            )
        }
    }

    /// The enchantment look of each held weapon: a cast enchantment with a use left.
    func weaponEnchantVisuals(of key: ReferenceKey) -> [WeaponEnchantVisual] {
        EnchantLooks(owner: self).weaponEnchantVisuals(of: key)
    }

    private func showWeaponEnchants(_ wanted: [WeaponEnchantVisual], on key: ReferenceKey) {
        let shown = coordinator.castingState.weaponEnchantVisuals[key] ?? []
        guard shown != wanted else { return }
        for look in shown where !wanted.contains(look) {
            coordinator.pendingCommands
                .append(.weaponEnchantVisual(look, actor: key, shown: false))
        }
        for look in wanted where !shown.contains(look) {
            coordinator.pendingCommands
                .append(.weaponEnchantVisual(look, actor: key, shown: true))
        }
        coordinator.castingState.weaponEnchantVisuals[key] = wanted.isEmpty ? nil : wanted
    }
}

extension MagicCoordinator.WeaponEnchantments {
    /// Finds the look each held weapon's enchantment shows.
    struct EnchantLooks {
        let owner: MagicCoordinator.WeaponEnchantments
    }
}

extension MagicCoordinator.WeaponEnchantments.EnchantLooks {
    func weaponEnchantVisuals(of key: ReferenceKey) -> [WeaponEnchantVisual] {
        guard
            let holder = owner.coordinator.world.actorValueHolder(for: key),
            let items = owner.coordinator.world.inventory?.baselines.items
        else { return [] }
        let left = owner.coordinator.world.equipment?.leftHand(on: InventoryHolder(actor: holder))
        return owner.castItems(of: holder).flatMap { profile -> [WeaponEnchantVisual] in
            guard
                let weapon = items.weapon(profile.item), var look = look(of: profile, on: holder)
            else { return [] }
            look.isBow = weapon.animationType == .bow
            var offHandLook = look
            offHandLook.isOffHand = true
            guard let left, left.item == profile.item else { return [look] }
            return left.paired ? [look, offHandLook] : [offHandLook]
        }
    }

    private func look(
        of profile: ItemEnchantmentProfile, on holder: ActorValueHolder
    ) -> WeaponEnchantVisual? {
        let charge = owner.enchantmentCharge(of: profile.item, on: holder)
        if let charge, charge.capacity > 0, charge.remaining < charge.costPerUse {
            return nil
        }
        let effects = owner.resolvedEffects(of: profile)
        guard
            let main = MainMagicEffect.index(of: effects, concentration: false),
            let effect = effects[main].effect,
            let data = effect.effect.data
        else { return nil }
        return data.enchantVisuals != nil
            ? WeaponEnchantVisual(
                plugin: effect.sourcePlugin, shader: nil, art: nil, visuals: data.enchantVisuals
            )
            : WeaponEnchantVisual(
                plugin: effect.sourcePlugin, shader: data.enchantShader, art: data.enchantArt
            )
    }
}
