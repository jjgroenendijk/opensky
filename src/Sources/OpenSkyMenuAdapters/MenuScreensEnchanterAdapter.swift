// The arcane enchanter's half of the crafting menu. See docs/skyrim/items/enchanting.md.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenus
import OpenSkySessionInterface

/// Part of `MenuScreensWorldAdapter`, over the crafting desk's host.
struct MenuScreensEnchanterAdapter {
    let game: any MenuScreensCraftingDeskHost
}

extension MenuScreensEnchanterAdapter: CraftingMenuEnchanter {
    var enchanterChoices: EnchanterChoices? {
        guard game.inventory.craftingReadout.craftingSnapshot.station?.enchants == true else {
            return nil
        }
        return game.magic.enchanter.enchanterChoices
    }

    var enchantingTexts: GameSettingTexts<EnchantingMenuText> {
        game.mapWorld.settingTexts()
    }

    func disenchant(_ item: FormID) -> EnchanterAnswer {
        game.magic.enchanter.disenchant(item)
    }

    func enchantRefusal(_ selection: EnchanterSelection) -> String? {
        game.magic.enchanter.refusal(of: selection)
    }

    func enchant(_ selection: EnchanterSelection) -> EnchanterAnswer {
        game.magic.enchanter.enchant(selection)
    }

    func enchantingSlider(_ selection: EnchanterSelection) -> EnchanterSlider? {
        game.magic.enchanter.slider(of: selection)
    }

    func preview(of selection: EnchanterSelection) -> EnchanterPreview {
        game.magic.enchanter.preview(of: selection)
    }

    func plainItemCard(_ item: FormID) -> InventoryItemCard? {
        guard
            let runtime = game.inventory.runtime,
            var card = game.inventory.itemCards.itemCard(for: item),
            let copy = runtime.inventory.copies(of: item, in: runtime.player)
                .first(where: { $0.enchantment == nil })
        else { return nil }
        card.name = game.inventory.itemCards.shownName(of: item, copy: copy)
        card.value = runtime.inventory.value(of: item, copy: copy)
        return card
    }
}
