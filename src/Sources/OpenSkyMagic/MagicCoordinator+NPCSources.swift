// Everything an NPC could cast or drink in a fight, and what its target makes of the effects
// (docs/skyrim/combat/magic-choice.md#tests-of-an-item).

import OpenSkyActorsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface

extension MagicCoordinator.NPCSources {
    /// `heldOnly` leaves out everything that is in no hand.
    public func sources(of holder: ActorValueHolder, heldOnly: Bool) -> [NPCMagicSource] {
        guard let caster = coordinator.caster else { return [] }
        coordinator.itemUse.grantAuthoredSpells(to: holder)
        guard !heldOnly else { return held(by: holder, caster: caster) }
        let all = spells(of: holder, caster: caster) + items(of: holder, caster: caster)
            + shouts(of: holder)
        return all.filter { isSkilled(holder, for: $0) }.map(ordered)
    }

    public func staff(_ item: FormID, for holder: ActorValueHolder) -> NPCMagicSource? {
        coordinator.caster.flatMap { staff(item, of: holder, caster: $0) }
    }

    /// The charge left on the staff in each hand.
    public func staffCharges(of holder: ActorValueHolder) -> [SpellHand: Float] {
        SpellHand.allCases.reduce(into: [:]) { charges, hand in
            guard let staff = coordinator.heldStaves.heldStaff(of: holder, in: hand)
            else { return }
            charges[hand] = charge(of: staff.profile, on: holder)
        }
    }

    public func isRunning(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool {
        coordinator.effects?.active(on: holder).contains { $0.source.record == spell } ?? false
    }

    /// The conditions of the magic effect alone. Those of the spell's entry are asked only
    /// once the effect is on its receiver.
    public func holds(
        _ effect: ResolvedSpellEffect, on holder: ActorValueHolder, by caster: ReferenceKey
    ) -> Bool {
        coordinator.withEffects { effects in
            guard let record = effect.effect?.effect else { return false }
            return effects.allows(record.conditions, on: holder, from: caster)
        } ?? false
    }

    /// The conditions of a magic effect record, asked about any object or about none.
    public func holds(
        _ conditions: ConditionList, subject: ReferenceKey?, target: ReferenceKey?
    ) -> Bool {
        coordinator.withEffects { effects in
            effects.holds(conditions, subject: subject, target: target)
        } ?? false
    }

    /// The weapon that a Bound Weapon effect makes, as a load-order form ID.
    public func boundWeapon(of effect: ResolvedSpellEffect) -> FormID? {
        guard
            let id = effect.effect?.id,
            let item = coordinator.associatedItem(of: ReferenceKey(resolved: id))
        else { return nil }
        return coordinator.effects?.effects.loadOrderFormID(item)
    }

    // MARK: - The parts

    /// Only what is in the hands, whatever skill it asks for.
    private func held(
        by holder: ActorValueHolder, caster: CasterRuntime
    ) -> [NPCMagicSource] {
        let book = caster.spellbook.state(of: holder)
        let readied = Set(SpellHand.allCases.compactMap(book.spell(in:)))
        let spells = readied.sorted().compactMap { key -> NPCMagicSource? in
            guard let spell = caster.spellbook.record(key) else { return nil }
            var source = NPCMagicSource(origin: .spell, spell: spell)
            source.heldIn = Set(SpellHand.allCases.filter { book.spell(in: $0) == key })
            return source
        }
        let staffs = Set(SpellHand.allCases.compactMap {
            coordinator.heldStaves.heldStaff(of: holder, in: $0)?.profile.item
        })
        return spells + staffs.sorted { $0.rawValue < $1.rawValue }
            .compactMap { staff($0, of: holder, caster: caster) }
    }

    private func ordered(_ source: NPCMagicSource) -> NPCMagicSource {
        var source = source
        source.order = switch source.origin {
        case let .scroll(item), let .staff(item), let .potion(item): item.rawValue
        case .spell: coordinator.effects?.effects.loadOrderFormID(source.key)?.rawValue ?? 0
        case let .shout(shout):
            coordinator.effects?.effects.loadOrderFormID(shout)?.rawValue ?? 0
        }
        return source
    }

    private func spells(
        of holder: ActorValueHolder, caster: CasterRuntime
    ) -> [NPCMagicSource] {
        let book = caster.spellbook.state(of: holder)
        return caster.spellbook.knownSpells(of: holder)
            .filter { $0.spellType == .spell || $0.spellType == .poison }
            .compactMap { spell in
                guard let hands = hands(of: spell, caster: caster) else { return nil }
                var source = NPCMagicSource(origin: .spell, spell: spell)
                source.hands = hands
                source.isPoison = spell.spellType == .poison
                source.cost = caster.cost(of: spell, caster: holder)
                source.heldIn = Set(SpellHand.allCases.filter { book.spell(in: $0) == spell.key })
                return source
            }
    }

    private func items(
        of holder: ActorValueHolder, caster: CasterRuntime
    ) -> [NPCMagicSource] {
        guard let inventory = coordinator.world.inventory else { return [] }
        let owner = InventoryHolder(actor: holder)
        let carried = inventory.inventory(of: owner)
        var seen = Set<FormID>()
        return carried.stacks.map(\.item).filter { seen.insert($0).inserted }
            .compactMap { item -> NPCMagicSource? in
                var source = scroll(item, of: holder, caster: caster)
                    ?? staff(item, of: holder, caster: caster)
                    ?? potion(item, in: inventory.baselines.items)
                source?.copies = Int(carried.count(of: item))
                return source
            }
    }

    private func scroll(
        _ item: FormID, of holder: ActorValueHolder, caster: CasterRuntime
    ) -> NPCMagicSource? {
        guard
            let spell = caster.spellbook.spells.resolve(
                item, fromPlugin: FormIDResolver.loadOrderSpaceName
            ),
            case .scroll = spell.record,
            let hands = hands(of: spell, caster: caster)
        else { return nil }
        let book = caster.spellbook.state(of: holder)
        var source = NPCMagicSource(origin: .scroll(item), spell: spell)
        source.hands = hands
        source.heldIn = Set(SpellHand.allCases.filter { book.spell(in: $0) == spell.key })
        return source
    }

    private func staff(
        _ item: FormID, of holder: ActorValueHolder, caster: CasterRuntime
    ) -> NPCMagicSource? {
        let owner = InventoryHolder(actor: holder)
        guard
            let items = coordinator.world.inventory?.baselines.items,
            let weapon = items.weapon(item), weapon.animationType == .staff,
            let hands = caster.spellbook.equipSlots.handChoice(
                of: weapon.equipType, fromPlugin: FormIDResolver.loadOrderSpaceName
            ),
            !hands.candidates.isEmpty,
            let profile = coordinator.weaponEnchantments.enchantmentProfile(of: item, on: owner),
            profile.isStaff,
            let id = items.definition(item)?.enchantment?.resolvedID,
            let spell = coordinator.enchantmentStore?.enchantment(id)?.staffSpell
        else { return nil }
        var source = NPCMagicSource(origin: .staff(item), spell: spell)
        source.hands = hands
        source.cost = caster.cost(of: spell, caster: holder)
        source.heldIn = Set(SpellHand.allCases.filter {
            coordinator.heldStaves.heldStaff(of: holder, in: $0)?.profile.item == item
        })
        return source
    }

    private func potion(_ item: FormID, in items: ItemDefinitionStore) -> NPCMagicSource? {
        guard
            let potion = items.ingestibles[item.rawValue],
            !potion.flags.contains(.poison),
            let store = coordinator.effects?.effects,
            let key = store.resolvedID(item, fromPlugin: FormIDResolver.loadOrderSpaceName)
        else { return nil }
        return NPCMagicSource(
            origin: .potion(item), key: ReferenceKey(resolved: key),
            effects: store.resolvedEffects(
                potion.effects, fromPlugin: coordinator.pluginName, castingType: .fireAndForget
            )
        )
    }

    private func shouts(of holder: ActorValueHolder) -> [NPCMagicSource] {
        coordinator.shoutVoice.npcShouts(of: holder).compactMap { shout in
            shout.words.last { $0.spell != nil }?.spell.map {
                NPCMagicSource(origin: .shout(ReferenceKey(resolved: shout.id)), spell: $0)
            }
        }
    }

    private func hands(
        of spell: ResolvedSpell, caster: CasterRuntime
    ) -> EquipSlotHandChoice? {
        caster.spellbook.equipSlots
            .handChoice(of: spell.record.equipType, fromPlugin: spell.sourcePlugin)
            .flatMap { $0.candidates.isEmpty ? nil : $0 }
    }

    /// Only a spell asks for a skill.
    private func isSkilled(_ holder: ActorValueHolder, for source: NPCMagicSource) -> Bool {
        guard source.origin == .spell, let values = coordinator.caster?.values else { return true }
        return source.neededSkills.allSatisfy { skill, level in
            values.value(at: skill, on: holder) ?? 0 >= level
        }
    }

    private func charge(
        of profile: ItemEnchantmentProfile, on holder: ActorValueHolder
    ) -> Float {
        guard let store = coordinator.effects?.store else { return 0 }
        return EnchantmentLedger(store: store, inventory: coordinator.world.inventory)
            .charge(of: profile, on: holder).remaining
    }
}
