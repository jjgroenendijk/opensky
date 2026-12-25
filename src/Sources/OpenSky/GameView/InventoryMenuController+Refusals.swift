// The inventory's item actions, and the ones the game refuses with a notice.
// See docs/skyrim/ui/inventory-menu.md#refused-actions.

import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMagic
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkySessionInterface
import OpenSkyWorld

extension InventoryMenuController {
    func perform(_ action: (InventoryMenuEntry) -> String) {
        guard let entry = model.selectedEntry else {
            lastActionText = "No row selected."
            return
        }
        if let inventory = game.inventory.runtime?.inventory {
            lastActionText = inventory.acting(on: entry.copy, of: entry.item, in: .player) {
                action(entry)
            }
        } else {
            lastActionText = action(entry)
        }
        refreshModel()
    }

    /// The menu is open but not drawn while a book shows.
    var isUnderBook: Bool {
        game.menuMode.stack.contains(BookMenuCoordinator.identifier)
    }

    var itemActions: InventoryItemActions {
        InventoryItemActions(game: game)
    }

    /// Activating an equipped row unequips it, as the vanilla menu does. A book opens over
    /// the inventory, which stays open but is not drawn.
    func activateSelection() {
        let books = game.menuScreens.book
        if let entry = model.selectedEntry, books.isBook(entry.item) {
            if books.readTome(entry.item, from: .player) {
                refreshModel()
                return
            }
            let start = itemPreview.presenter.glideStart
            itemPreview.putAway(renderer: game.renderer)
            returnsToRows = true
            books.open(item: entry.item, takeOffer: nil, copy: entry.copy, start: start)
            return
        }
        if let entry = model.selectedEntry, askBeforePoison(entry) {
            return
        }
        perform { itemActions.use($0.item) }
    }

    /// A poison the weapon can take asks first; Yes puts it on.
    private func askBeforePoison(_ entry: InventoryMenuEntry) -> Bool {
        let item = entry.item
        guard
            let question = itemDetails.poisonQuestion(
                item, refusal: itemActions.refusal(.consume, of: item)
            )
        else { return false }
        itemDetails.ask(question) { [weak self] yes in
            guard let self, yes, isOpen, model.selectedEntry?.item == item else { return }
            perform { itemActions.use($0.item) }
        }
        lastActionText = question
        return true
    }

    func dropSelection(count: Int32 = 1) {
        perform { entry in
            itemActions.refusal(.drop, of: entry.item)
                ?? game.inventory.itemActions.dropPlayerItem(entry.item, count: count).text
        }
    }
}

/// Uses and refuses the inventory menu's items. It holds the host, not the menu.
struct InventoryItemActions {
    let game: any InventoryMenuHost

    /// The refusal notice of `request` on `item`, shown on the HUD, or nil to go on.
    func refusal(_ request: ItemRequest, of item: FormID) -> String? {
        guard let text = ItemRefusalRule.refusal(request, facts(for: item)) else { return nil }
        let notice = game.mapWorld.settingTexts(ItemRefusalText.self)[text]
        game.hud.showNotification(notice)
        return notice
    }

    func request(for use: ItemUse, item: FormID) -> ItemRequest {
        switch use {
        case .applyPoison, .consume: .consume
        case .unequip: .unequip
        case .equip:
            .equip(isArmour: definition(of: item)?.family == .armor)
        }
    }

    private func facts(for item: FormID) -> ItemRequestFacts {
        var facts = ItemRequestFacts()
        let family = definition(of: item)?.family
        facts.isKey = family == .key
        facts.isNonPlayable = definition(of: item)?.isPlayable == false
        facts.isQuestItem = game.inventory.scriptItems.isQuestItem(item)
        facts.canBeFavourite = family.map(Self.favouriteFamilies.contains) ?? true
        facts.isEquipped = game.inventory.consumables.use(of: item) == .unequip
        facts.playerIsAttacking = game.combat.playerActionFacts?.attackState.isAttacking == true
        let status = game.gameSession?.locomotion.status
        facts.playerIsAirborne = status.map { !$0.isGrounded } ?? false
        facts.hasDropRoom = game.inventoryWorld.dropPlacement(of: nil) != nil
        return facts
    }

    private func definition(of item: FormID) -> ItemDefinition? {
        game.inventory.runtime?.inventory.baselines.items.definition(item)
    }

    /// Spells and shouts are marked in the magic menu.
    private static let favouriteFamilies: Set<ItemDefinition.Family> = [
        .armor, .ammunition, .ingestible, .ingredient, .scroll, .weapon
    ]

    /// The left attack button puts a weapon into the left hand, or takes the left-hand
    /// weapon off. Any other row is used as activate uses it.
    func useInLeftHand(_ item: FormID) -> String {
        let inventory = game.inventory
        let use = inventory.consumables.use(of: item)
        let inLeft = inventory.equipment?.leftHand(on: .player)?.item == item
        guard use == .equip || (use == .unequip && !inLeft) else { return self.use(item) }
        if let refused = refusal(request(for: .equip, item: item), of: item) {
            return refused
        }
        return game.inventoryWorld.run(
            inventory.equipmentChanges.equipItem(item, on: .player, hand: .leftHand)
        ).text
    }

    func use(_ item: FormID) -> String {
        let inventory = game.inventory
        let use = inventory.consumables.use(of: item)
        if let refused = refusal(request(for: use, item: item), of: item) {
            return refused
        }
        switch use {
        case .applyPoison: return inventory.consumables.applyPoison(item)
            .text(game.mapWorld.settingTexts())
        case .consume: return game.magic.itemUse.consumeMagicItem(item).text
        case .unequip:
            return game.inventoryWorld.run(inventory.equipmentChanges.unequipItem(
                item,
                on: .player
            ))
            .text
        case .equip:
            return game.inventoryWorld.run(inventory.equipmentChanges.equipItem(item, on: .player))
                .text
        }
    }
}
