// The inventory menu's item card for one carried item. See docs/skyrim/ui/inventory-menu.md.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface

extension InventoryCoordinator.ItemCards {
    /// Nil without game data or for an item no plugin describes.
    public func itemCard(for item: FormID) -> InventoryItemCard? {
        guard
            let runtime = coordinator.runtime,
            let definition = runtime.inventory.baselines.items.definition(item)
        else {
            return nil
        }
        let items = runtime.inventory.baselines.items
        let favourites = coordinator.favouriteItems.playerFavourites
        var card = InventoryItemCard(
            layout: Self.layout(of: definition, items: items),
            name: coordinator.name(of: item),
            kind: Self.kind(of: definition, items: items),
            value: runtime.inventory.bestCopyValue(of: item, in: runtime.player),
            weight: items.shownWeight(of: item),
            damage: items.weapons[item.rawValue].map { Int($0.damage) },
            // DNAM holds the rating times 100.
            armourRating: items.armor[item.rawValue].map { Float($0.armorRating & 0xFFFF) / 100 },
            effects: effectLines(of: item, items: items),
            enchantment: coordinator.world.enchantmentLine(of: item, on: runtime.player.key),
            isStolen: runtime.inventory.judgedInventory(of: runtime.player)
                .stolenCount(of: item) > 0,
            hotkey: favourites.hotkey(of: item),
            isFavourite: favourites.contains(item)
        )
        if definition.family == .armor {
            card.skillText = skillText(of: items.armor[item.rawValue]?.bodyTemplate?.armorType)
            card.warmth = coordinator.world.warmthKeywords(of: item).map(ArmourWarmth.points)
            card.warmthChange = card.warmth.map { warmthChange(of: item, points: $0) }
        }
        if let scroll = items.scrolls[item.rawValue], let effects = coordinator.magicEffects {
            card.potionType = ScrollCard.potionType(actorValue: ScrollCard.mainActorValue(
                of: scroll, effects: effects, plugin: coordinator.magicItemPlugin
            ))
        }
        card.isQuestItem = coordinator.scriptItems.isQuestItem(item)
        if case let .inline(text)? = definition.description, !text.isEmpty {
            card.description = text
        }
        return card
    }

    /// A worn piece replaces itself, so its own change is 0.
    private func warmthChange(of item: FormID, points: Int) -> Int {
        guard let runtime = coordinator.runtime else { return points }
        let armour = runtime.inventory.baselines.items.armor
        let slots = { (piece: FormID) in armour[piece.rawValue]?.bodyTemplate?.slots ?? [] }
        let worn = runtime.inventory.inventory(of: runtime.player).equipped.map { piece in
            (
                slots: slots(piece),
                points: ArmourWarmth.points(coordinator.world.warmthKeywords(of: piece) ?? [])
            )
        }
        return ArmourWarmth.change(points: points, slots: slots(item), worn: worn)
    }

    private func skillText(of type: ArmorType?) -> String {
        let name: String? = switch type {
        case .light: "Light Armor"
        case .heavy: "Heavy Armor"
        case .clothing, nil: nil
        }
        guard let name, let index = ActorValueIdentity.index(named: name) else { return "" }
        return coordinator.world.skillName(at: index)
    }

    /// See docs/skyrim/ui/journal.md#display-names.
    public func shownName(of item: FormID, copy: ItemCopy) -> String {
        let own = coordinator.name(of: item)
        let name = copy.questText.flatMap { coordinator.world.questName($0, baseName: own) }
            ?? copy.name ?? own
        return tempered(name, item: item, level: copy.level)
    }

    /// `name (Fine)` for a tempered copy.
    func tempered(_ name: String, item: FormID, level: Int32) -> String {
        guard level > 0 else { return name }
        let isWeapon = coordinator.runtime?.inventory.baselines.items.weapon(item) != nil
        return "\(name) (\(coordinator.texts.tempering.name(level: level, isWeapon: isWeapon)))"
    }

    private func effectLines(of item: FormID, items: ItemDefinitionStore) -> [String] {
        if let ingredient = items.ingredients[item.rawValue] {
            let knowledge = coordinator.alchemyLab.ingredientKnowledge
            return ingredient.effects.indices.map { index in
                knowledge.knows(index, of: item) ? coordinator.alchemyLab
                    .effectName(ingredient.effects[
                        index
                    ].effect) : "?"
            }
        }
        let effects = items.ingestibles[item.rawValue]?.effects
            ?? items.scrolls[item.rawValue]?.effects ?? []
        return effects.map { entry in
            var line = coordinator.alchemyLab.effectName(entry.effect)
            if entry.magnitude > 0 {
                line += " \(Int(entry.magnitude.rounded()))"
            }
            if entry.duration > 0 {
                line += " for \(entry.duration) s"
            }
            return line
        }
    }

    private static func layout(of definition: ItemDefinition, items: ItemDefinitionStore)
        -> InventoryItemCard.Layout
    {
        switch definition.family {
        case .armor: .armour
        case .weapon, .ammunition: .weapon
        case .book: .book
        case .ingestible:
            items.ingestibles[definition.formID.rawValue]?.flags.contains(.food) == true
                ? .food : .potion
        case .scroll: .potion
        case .ingredient: .ingredient
        case .key: .key
        case .soulGem: .soulGem
        case .miscellaneous, .apparatus, .light: .misc
        }
    }

    private static func kind(of definition: ItemDefinition, items: ItemDefinitionStore) -> String {
        switch definition.family {
        case .armor: "Armour"
        case .ammunition: "Ammunition"
        case .apparatus: "Apparatus"
        case .book: items.teachesSpell(definition.formID) != nil ? "Spell tome" : "Book"
        case .ingestible:
            items.ingestibles[definition.formID.rawValue].map { potion in
                potion.flags.contains(.food) ? "Food"
                    : potion.flags.contains(.poison) ? "Poison" : "Potion"
            } ?? "Potion"
        case .ingredient: "Ingredient"
        case .key: "Key"
        case .light: "Light"
        case .miscellaneous: "Misc"
        case .scroll: "Scroll"
        case .soulGem: "Soul gem"
        case .weapon: "Weapon"
        }
    }
}
