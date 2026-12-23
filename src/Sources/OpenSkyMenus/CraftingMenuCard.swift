// The crafting menu's item card, the line under it, the station's description, and the
// skill bar in the bottom bar. See docs/opensky/ui/crafting-menu.md#item-card-and-skill-bar.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyInventoryInterface

/// The open station's skill as the bottom bar shows it.
nonisolated public struct CraftingSkillBar: Equatable, Sendable {
    public let name: String
    public let level: Int
    /// Experience toward the next level, 0 to 1.
    public let progress: Float

    public init(name: String, level: Int, progress: Float) {
        self.name = name
        self.level = level
        self.progress = progress
    }
}

extension CraftingMenuCoordinator {
    /// The card of the highlighted row, or nil for none.
    func cardInfo() -> [String: AS2Value]? {
        guard let world, let row = model.selected else { return nil }
        let index = Int(row.tag)
        let item: FormID?
        switch mode {
        case .enchanting:
            return CraftingEnchanterCard(owner: self).info(for: row)
        case .alchemy:
            if let potion = world.potionCard {
                return InventoryMenuMovieBridge.itemCardInfo(potion)
            }
            item = ingredients.indices.contains(index) ? ingredients[index].id : nil
        case .create, .improve:
            item = recipes.indices.contains(index) ? recipes[index].created : nil
        }
        return item.flatMap(world.craftingItemCard).map(InventoryMenuMovieBridge.itemCardInfo)
    }

    func cardLine() -> String {
        guard let world else { return "" }
        let texts = world.craftingLineTexts
        let entries: [CraftingLineEntry] = switch mode {
        case .enchanting:
            CraftingEnchanterCard(owner: self).lineEntries()
        case .alchemy:
            (0 ..< 3).map { place in
                CraftingLineEntry(
                    choice: ingredients.first { $0.place == place }?.itemName,
                    empty: texts[place < 2 ? .ingredient : .optional]
                )
            }
        case .create, .improve:
            model.selected.flatMap { row in
                recipes.indices.contains(Int(row.tag)) ? recipes[Int(row.tag)].requirements : nil
            } ?? []
        }
        return CraftingLineEntry.html(title: texts[.requires], entries: entries)
    }

    /// Sent on each publish, because a craft changes the skill.
    func publishHeader(_ runtime: SWFMovieRuntime) {
        CraftingMenuMovieBridge.publishHeader(
            description: world?.craftingDescription ?? "", skill: world?.craftingSkill,
            runtime: runtime
        )
    }

    func publishCard(_ runtime: SWFMovieRuntime) {
        let makesRecipes = mode == .create || mode == .improve
        CraftingMenuMovieBridge.publishCard(
            cardInfo(), line: cardLine(), hidesLine: makesRecipes, runtime: runtime
        )
    }
}

nonisolated extension CraftingMenuMovieBridge {
    /// `ICT_CRAFT_ENCHANTING` in the movie's `InventoryDefines`.
    static let craftEnchantingCardType = 15

    /// `ItemInfo.itemInfo` takes the card as the inventory builds it, and the menu's
    /// `FadeInfoCard` shows it. Without a card the card fades out, and with `hidesLine` the
    /// line under it goes too.
    static func publishCard(
        _ info: [String: AS2Value]?, line: String, hidesLine: Bool, runtime: SWFMovieRuntime
    ) {
        MenuMovieText.assign(
            .boolean(hidesLine), member: "bHideAdditionalDescription", atPath: menuPath,
            runtime: runtime
        )
        if let field = runtime.node(atPath: additionalDescriptionPath, from: runtime.root) {
            runtime.setHTMLText(line, of: field)
        }
        guard let info else {
            runtime.callMovie("FadeInfoCard", atPath: menuPath, arguments: [.boolean(false)])
            return
        }
        let object = runtime.runtime.makeObject()
        for name in info.keys.sorted() {
            object.assign(info[name] ?? .undefined, for: name)
        }
        runtime.callMovie("__set__itemInfo", atPath: itemInfoPath, arguments: [.object(object)])
        runtime.callMovie("FadeInfoCard", atPath: menuPath, arguments: [.boolean(true)])
    }

    /// The description replaces the movie's own "Select items to craft".
    /// `UpdateCraftingInfo(skill, level, percent)` turns the bottom bar into the skill bar.
    static func publishHeader(
        description: String, skill: CraftingSkillBar?, runtime: SWFMovieRuntime
    ) {
        MenuMovieText.set(description, atPath: menuDescriptionPath, runtime: runtime)
        guard let skill else { return }
        runtime.callMovie(
            "UpdateCraftingInfo", atPath: bottomBarPath,
            arguments: [
                .string(skill.name), .integer(skill.level),
                .number(Double(skill.progress * 100))
            ]
        )
    }
}

extension CraftingEnchanterCard {
    /// See docs/skyrim/items/crafting.md#the-enchanters-card.
    func info(for row: ItemListRow) -> [String: AS2Value]? {
        guard
            let world = owner.world, let pick = owner.enchanting.pick(of: row)
        else { return nil }
        if case let .destroy(item) = pick {
            return world.craftingItemCard(item).map(InventoryMenuMovieBridge.itemCardInfo)
        }
        let selection = owner.enchanting.shownSelection
        let preview = world.enchanter.preview(of: selection)
        guard
            var info = finishedInfo(pick, selection: selection, preview: preview)
            ?? partInfo(pick, row: row, selection: selection, preview: preview)
        else { return nil }
        info["type"] = .integer(CraftingMenuMovieBridge.craftEnchantingCardType)
        info["totalCharges"] = .integer(preview.uses)
        info["usedCharge"] = .number(Double(preview.chargePercent))
        if owner.isSliderOpen {
            info["sliderShown"] = .boolean(true)
        }
        return info
    }

    /// The made item, once its parts are chosen and the open list shows it.
    private func finishedInfo(
        _ pick: CraftingMenuEnchanting.Pick, selection: EnchanterSelection,
        preview: EnchanterPreview
    ) -> [String: AS2Value]? {
        guard let item = selection.item, !selection.bases.isEmpty else { return nil }
        if case .gem = pick, selection.gem == nil {
            return nil
        }
        guard var card = owner.world?.enchanter.plainItemCard(item) else { return nil }
        card.name = selection.name ?? card.name
        if card.value > 0 {
            card.value = Int32(clamping: Int64(card.value) + Int64(preview.addedValue))
        }
        var info = InventoryMenuMovieBridge.itemCardInfo(card)
        info["effects"] = .string(preview.effects)
        return info
    }

    private func partInfo(
        _ pick: CraftingMenuEnchanting.Pick, row: ItemListRow, selection: EnchanterSelection,
        preview: EnchanterPreview
    ) -> [String: AS2Value]? {
        switch pick {
        case let .destroy(item):
            return owner.world?.craftingItemCard(item).map(InventoryMenuMovieBridge.itemCardInfo)
        case let .item(item):
            return owner.world?.enchanter.plainItemCard(item)
                .map(InventoryMenuMovieBridge.itemCardInfo)
        case let .base(base):
            let isChosen = selection.bases.contains(base.key)
            return [
                "name": .string(row.name),
                "effects": .string(isChosen ? preview.effects : base.effects)
            ]
        case let .gem(gem):
            var info = owner.world?.craftingItemCard(gem.item)
                .map(InventoryMenuMovieBridge.itemCardInfo)
            info?["soulLVL"] = .string(gem.soulName)
            return info
        }
    }

    /// The item, a place for each allowed enchantment, and the soul gem.
    func lineEntries() -> [CraftingLineEntry] {
        guard
            let enchanter = owner.world?.enchanter, let choices = enchanter.enchanterChoices
        else { return [] }
        let selection = owner.enchanting.selection
        let texts = enchanter.enchantingTexts
        let item = choices.enchantable.first { $0.id == selection.item }?.name
        let bases = selection.bases.compactMap { key in
            choices.enchantments.first { $0.key == key }?.name
        }
        let places = (0 ..< max(choices.allowedEnchantments, 1)).map { place in
            CraftingLineEntry(
                choice: bases.indices.contains(place) ? bases[place] : nil,
                empty: texts[.enchantment]
            )
        }
        return [CraftingLineEntry(choice: item, empty: texts[.item])] + places
            + [CraftingLineEntry(choice: selection.gem?.name, empty: texts[.soulGem])]
    }
}
