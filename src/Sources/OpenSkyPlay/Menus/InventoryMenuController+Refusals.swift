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
    func perform(isMove: Bool = false, _ action: (InventoryMenuEntry) -> String) {
        guard let entry = model.selectedEntry else {
            lastActionText = "No row selected."
            return
        }
        if let inventory = game.inventory.runtime?.inventory {
            lastActionText = isMove
                ? inventory.movingRow(entry.copy, of: entry.item, in: .player) { action(entry) }
                : inventory.acting(on: entry.copy, of: entry.item, in: .player) { action(entry) }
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

    /// Uses the row as `press` asks. A book opens over the inventory, which stays open but is
    /// not drawn.
    func activateSelection(_ press: HandPress = .activate) {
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
        perform { itemActions.use($0.item, press) }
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
            perform { itemActions.use($0.item, .activate) }
        }
        lastActionText = question
        return true
    }

    func dropSelection(count: Int32 = 1) {
        perform(isMove: true) { entry in
            itemActions.refusal(.drop, of: entry.item)
                ?? game.inventory.itemActions.dropPlayerItem(entry.item, count: count).text
        }
    }
}

/// Uses and refuses the inventory menu's items. It holds the host, not the menu.
struct InventoryItemActions {
    let game: any InventoryMenuHost
    private static let cancelSound = "UIMenuCancel"

    /// The refusal notice of `request` on `item`, shown on the HUD, or nil to go on.
    func refusal(_ request: ItemRequest, of item: FormID) -> String? {
        guard let text = ItemRefusalRule.refusal(request, facts(for: item)) else { return nil }
        let notice = game.mapWorld.settingTexts(ItemRefusalText.self)[text]
        if
            game.inventory.scriptItems.isLockedOn(item),
            [.cannotEquip, .cannotUnequip].contains(text)
        {
            game.hud.showNotice(notice, sound: Self.cancelSound)
        } else {
            game.hud.showNotification(notice)
        }
        return notice
    }

    func request(for use: ItemUse, item: FormID) -> ItemRequest {
        switch use {
        case .applyPoison, .consume: .consume
        case .unequip: .unequip
        case .equip: .equip
        }
    }

    private func facts(for item: FormID) -> ItemRequestFacts {
        var facts = ItemRequestFacts()
        let family = definition(of: item)?.family
        facts.isKey = family == .key
        facts.isLockedOn = game.inventory.scriptItems.isLockedOn(item)
        facts.isSecondBoundEnchantment = game.magic.weaponEnchantments
            .refusesWornEnchantment(of: item, on: .player)
        facts.cannotBeWorn = game.inventory.equipment?.occupancy(of: item).isEmpty == true
        facts.isQuestItem = game.inventory.scriptItems.isQuestItem(item)
        facts.canBeFavourite = family.map(Self.favouriteFamilies.contains) ?? true
        facts.isEquipped = game.inventory.consumables.use(of: item) == .unequip
            || game.magic.playerHands.readiedScrolls.contains(item)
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

    /// The line of one use; a refusal already showed it.
    struct UseLine {
        let text: String
        var isRefusal = false
    }

    func use(_ item: FormID, _ press: HandPress) -> String {
        useLine(item, press).text
    }

    /// Uses a carried item: a thing for the hands goes to the hand `press` asks for or comes
    /// off, and anything else is consumed, worn, or taken off
    /// (docs/skyrim/items/hands.md#the-hand-of-each-input).
    func useLine(_ item: FormID, _ press: HandPress) -> UseLine {
        guard let action = game.magic.playerHands.action(for: item, press) else {
            let use = game.inventory.consumables.use(of: item)
            if use == .equip, isQuestAmmunition(item) {
                return UseLine(text: "", isRefusal: true)
            }
            if let refused = refusal(request(for: use, item: item), of: item) {
                return UseLine(text: refused, isRefusal: true)
            }
            return UseLine(text: perform(use, of: item))
        }
        let request: ItemRequest
        switch action {
        case .ready: request = isNewScroll(item) ? .readyScroll : .equip
        case .takeOff: request = .unequip
        case .nothing: return UseLine(text: "")
        }
        if let refused = refusal(request, of: item) {
            // A scroll is refused only after its hand was emptied.
            if request == .readyScroll, case let .ready(hands) = action {
                game.magic.playerHands.clear(hands)
            }
            return UseLine(text: refused, isRefusal: true)
        }
        return UseLine(
            text: game.magic.playerHands.useScroll(item, action) ?? changeHands(item, action)
        )
    }

    /// A scroll that no hand holds yet. A second copy skips the test for quest items.
    private func isNewScroll(_ item: FormID) -> Bool {
        definition(of: item)?.family == .scroll
            && !game.magic.playerHands.readiedScrolls.contains(item)
    }

    /// Arrows and bolts that a quest holds are refused without a notice.
    private func isQuestAmmunition(_ item: FormID) -> Bool {
        definition(of: item)?.family == .ammunition
            && game.inventory.scriptItems.isQuestItem(item)
    }

    private func changeHands(_ item: FormID, _ action: HandAction) -> String {
        let changes = game.inventory.equipmentChanges
        switch action {
        case let .ready(hands):
            return game.inventoryWorld.run(changes.equipItem(item, on: .player, hand: hands)).text
        case let .takeOff(hands):
            return game.inventoryWorld
                .run(changes.unequipItem(item, on: .player, from: hands)).text
        case .nothing: return ""
        }
    }

    private func perform(_ use: ItemUse, of item: FormID) -> String {
        let inventory = game.inventory
        switch use {
        case .applyPoison: return inventory.consumables.applyPoison(item)
            .text(game.mapWorld.settingTexts())
        case .consume: return game.magic.itemUse.consumeMagicItem(item).text
        case .unequip:
            return game.inventoryWorld
                .run(inventory.equipmentChanges.unequipItem(item, on: .player)).text
        case .equip:
            return game.inventoryWorld.run(inventory.equipmentChanges.equipItem(item, on: .player))
                .text
        }
    }
}
