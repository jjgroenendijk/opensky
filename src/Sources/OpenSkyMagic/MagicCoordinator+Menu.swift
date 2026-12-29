// The magic menu's view of the spellbook: the player's known spells with their kind
// and hands, and readying one by its position in that list.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface

extension MagicCoordinator.MagicMenu {
    public var magicMenuSpells: [MagicMenuSpell] {
        SpellCards(owner: self).magicMenuSpells
    }

    /// The level is the minimum skill level of the costliest effect, the effect that
    /// also picks the school.
    private func card(
        of spell: ResolvedSpell, caster: CasterRuntime, texts: MagicTexts
    ) -> MagicMenuSpellCard {
        SpellCards(owner: self).card(of: spell, caster: caster, texts: texts)
    }

    /// The spell's own description, or else the description of each effect the player
    /// would get, with its numbers after the player's perks. See
    /// docs/skyrim/magic/active-effects.md.
    private func cardText(of spell: ResolvedSpell) -> String {
        if let own = spell.localizedDescription, !own.isEmpty {
            return own
        }
        let shown = spell.effects.filter { entry in
            !(entry.effect?.effect.data?.flags.contains(.hideInUI) ?? false)
                && entryHoldsForPlayer(entry.item.conditions)
        }
        let scaled = coordinator.perkEffects.perkScaledForMenu(shown.map(\.item), of: spell)
        return zip(shown, scaled).map { entry, values in
            line(of: entry, values: values)
        }.joined(separator: " ")
    }

    /// The effect text of an item: each shown effect with its value from `values`.
    func text(of effects: [ResolvedSpellEffect], values: [MagicItemEffect]) -> String {
        zip(effects, values).filter { entry, _ in
            !(entry.effect?.effect.data?.flags.contains(.hideInUI) ?? false)
        }.map { line(of: $0, values: $1) }.joined(separator: " ")
    }

    private func line(of entry: ResolvedSpellEffect, values: MagicItemEffect) -> String {
        let flags = entry.effect?.effect.data?.flags ?? []
        let filled = MagicDescriptionText.Values(
            magnitude: flags.contains(.noMagnitude) ? nil : values.magnitude,
            duration: flags.contains(.noDuration) ? nil : Float(values.duration),
            area: flags.contains(.noArea) ? nil : Float(values.area)
        )
        guard let template = entry.effect?.localizedDescription, !template.isEmpty else {
            return [entry.displayName, filled.magnitude.map(Self.shownNumber)]
                .compactMap(\.self).joined(separator: " ")
        }
        return MagicDescriptionText.filled(template, values: filled) {
            coordinator.world.globalValue(editorID: $0)
        }
    }

    private static func shownNumber(_ value: Float) -> String {
        MagicDescriptionText.highlighted(MagicDescriptionText.number(value))
    }

    /// An entry's conditions ask about the actor that gets the effect, here the player.
    /// Without an effect runtime every entry shows.
    private func entryHoldsForPlayer(_ list: ConditionList) -> Bool {
        guard
            !list.conditions.isEmpty,
            coordinator.effects != nil,
            let player = coordinator.world.actorValueHolder(for: .player)
        else { return true }
        return coordinator.effects?.allows(list, on: player) ?? true
    }

    /// The effects on the player, for the menu's last tab. An effect with an end shows
    /// the whole seconds it has left.
    public var magicMenuActiveEffects: [MagicMenuSpell] {
        SpellCards(owner: self).magicMenuActiveEffects
    }

    /// The effect's own description with its running magnitude and duration filled in,
    /// or its name and magnitude when it has none.
    private func activeEffectText(
        of effect: ActiveEffect, runtime: ActiveEffectRuntime, name: String
    ) -> String {
        let record = runtime.effects.effect(key: effect.effect)
        let flags = record?.effect.data?.flags ?? []
        let magnitude = effect.values.first?.magnitude
        let filled = MagicDescriptionText.Values(
            magnitude: flags.contains(.noMagnitude) ? nil : magnitude,
            duration: flags.contains(.noDuration) ? nil : effect.duration,
            area: nil
        )
        guard let template = record?.localizedDescription, !template.isEmpty else {
            return [name, filled.magnitude.map(Self.shownNumber)]
                .compactMap(\.self).joined(separator: " ")
        }
        return MagicDescriptionText.filled(template, values: filled) {
            coordinator.world.globalValue(editorID: $0)
        }
    }

    public var magicMenuCategoryOrder: [String] {
        coordinator.texts.magic.menuCategoryOrder
    }

    /// The last tab's title.
    public var magicMenuActiveEffectsTitle: String {
        coordinator.texts.magic.word("sActiveEffects", or: "ACTIVE EFFECTS")
    }

    /// Selects the known spell at `index` and readies it or takes it off, as `press` asks.
    @discardableResult
    func useKnownSpell(at index: Int, _ press: HandPress) -> CastingActionOutcome {
        let listed = listedSpells
        guard
            listed.indices.contains(index),
            let position = coordinator.controlPanels.playerKnownSpells()
                .firstIndex(where: { $0.key == listed[index].key })
        else { return coordinator.recordCasting(.noSpellSelected) }
        coordinator.castingState.selection = position
        return coordinator.controlPanels.useSelectedSpell(press)
    }

    /// The menu lists spells and powers. An ability or a disease shows only under the
    /// effects on the player, so it can never be readied in a hand.
    var listedSpells: [ResolvedSpell] {
        coordinator.controlPanels.playerKnownSpells().filter { spell in
            switch spell.spellType {
            case .spell, .power, .lesserPower: true
            default: false
            }
        }
    }
}

extension MagicCoordinator.MagicMenu {
    /// A harmful effect drains the player's health each second, such as poison or fire.
    /// The game then refuses rest (`sNoWaitTakingHealthDamage`).
    public var isPlayerTakingHealthDamage: Bool {
        guard
            let runtime = coordinator.effects,
            let health = ActorValueIdentity.index(named: "Health")
        else { return false }
        return runtime.active(on: .player).contains { effect in
            effect.isDetrimental && effect.mode == .perSecond
                && effect.values.contains { $0.index == health && $0.magnitude > 0 }
        }
    }
}

extension MagicCoordinator.MagicMenu {
    /// Builds the spell list and the active effects of the magic menu.
    struct SpellCards {
        let owner: MagicCoordinator.MagicMenu

        var magicMenuSpells: [MagicMenuSpell] {
            let coordinator = owner.coordinator
            guard let caster = coordinator.caster else { return [] }
            let book = caster.spellbook.state(of: .player)
            let texts = coordinator.texts.magic
            let power = coordinator.world.shoutKnowledge.equippedPower
            return owner.listedSpells.map { spell in
                var row = MagicMenuSpell(
                    name: spell.displayName,
                    isReadied: !book.hands(of: spell.key).isEmpty || spell.key == power,
                    category: texts.menuCategory(of: spell.spellType, magicSkill: spell.magicSkill),
                    card: owner.card(of: spell, caster: caster, texts: texts)
                )
                row.hands = book.hands(of: spell.key)
                row.displayObject = spell.menuDisplayObject
                return row
            }
        }

        func card(
            of spell: ResolvedSpell, caster: CasterRuntime, texts: MagicTexts
        ) -> MagicMenuSpellCard {
            let costliest = spell.effects.max { $0.cost < $1.cost }
            let isPower = spell.spellType == .power || spell.spellType == .lesserPower
            var card = MagicMenuSpellCard(
                kind: isPower ? .power : .spell,
                effects: owner.cardText(of: spell),
                cost: Int(caster.cost(of: spell, caster: .player).rounded()),
                costIsPerSecond: spell.data?.castingType == .concentration,
                level: texts
                    .level(minimumSkill: costliest?.effect?.effect.data?.minimumSkillLevel ?? 0)
            )
            card.magicSkill = spell.magicSkill
            return card
        }

        var magicMenuActiveEffects: [MagicMenuSpell] {
            let coordinator = owner.coordinator
            guard let runtime = coordinator.effects else { return [] }
            return runtime.active(on: .player).map { effect in
                let name = coordinator.effectsPanel.readout(of: effect, runtime: runtime).name
                let secondsLeft = effect.lifetime > 0 ? Int(effect.remaining.rounded(.down)) : nil
                var row = MagicMenuSpell(
                    name: name, isReadied: false, card: MagicMenuSpellCard(
                        kind: .activeEffect(secondsLeft: secondsLeft),
                        effects: owner.activeEffectText(of: effect, runtime: runtime, name: name)
                    )
                )
                row.isNegative = effect.isDetrimental
                return row
            }
        }
    }
}
