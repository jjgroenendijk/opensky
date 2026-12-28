// Transactions, merchant nomination, barter and the readout snapshot for the
// container and barter menus. Every refusal lands in `lastActionText` and
// leaves the world untouched.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyQuestsInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

extension ContainerMenuController {
    // MARK: - Merchant nomination

    /// Binds one container interaction as the menu's target. The holder
    /// matches the one a crosshair search opens.
    @discardableResult
    func nominate(_ interaction: PlacedInteraction) -> Bool {
        guard let holder = game.inventory.containerTrade.containerHolder(for: interaction)
        else { return false }
        target(holder, name: interaction.name)
        containerInteraction = interaction
        return true
    }

    // MARK: - Barter

    /// Opens the barter menu on `actor`'s vendor stock, as
    /// `Actor.ShowBarterMenu` does. `override` is the dev readout's vendor faction.
    ///
    /// - Returns: a readout line, which also lands in the menu's action text.
    @discardableResult
    func openBarter(
        with actor: ReferenceKey,
        vendorFaction override: ReferenceKey? = nil
    ) -> String {
        let found = deals.barterPartner(with: actor, vendorFaction: override)
        guard let partner = found.partner else {
            if found.opensEmpty {
                openEmptyBarter(with: actor)
            }
            return note(found.line)
        }
        close()
        target(partner.holder, name: partner.name, vendor: partner.vendor, merchant: actor)
        vendorOwnStock = partner.ownStock
        setMode(.barter)
        open()
        return note(found.line)
    }

    /// The menu opens for an actor with no vendor faction too. The player's side then shows
    /// every item, because no buy and sell list limits it.
    private func openEmptyBarter(with actor: ReferenceKey) {
        close()
        let holder = deals.actorPartner(of: actor)?.holder
            ?? InventoryHolder(key: actor, owner: .actor(base: FormID(0)))
        target(holder, name: game.dialogueWorld.speakerLabel(for: actor), merchant: actor)
        hidesVendorSide = true
        setMode(.barter)
        open()
    }

    /// Opens the container menu on a living actor's own items, as a follower's
    /// trade does. The holder is the one a corpse search uses.
    func openInventory(of actor: ReferenceKey) {
        guard let partner = deals.actorPartner(of: actor) else { return }
        close()
        target(partner.holder, name: partner.name)
        teammateTarget = actor
        setMode(.container)
        open()
    }

    /// Opens `actor`'s pockets, as activating a living actor while sneaking does
    /// (UESP "Skyrim:Pickpocket"). False when the actor has no inventory to show. A target
    /// that caught the player lately refuses with a notice, which also counts as handled.
    @discardableResult
    func openPickpocket(of actor: ReferenceKey) -> Bool {
        if deals.showsPocketRefusal(by: actor) {
            return true
        }
        openInventory(of: actor)
        guard isOpen, container?.key == actor else { return false }
        teammateTarget = nil
        pickpocketTarget = actor
        // Pockets show as a plain container, not as a follower's items.
        refreshModel()
        note("Pickpocketing \(containerName ?? actor.description).")
        return true
    }

    // MARK: - Transactions

    /// Take, store, buy or sell, according to the mode and the side. A stack of
    /// more than five asks how many first, as the vanilla movies do. A weightless stack
    /// leaves a container whole.
    func activateSelection() {
        readsNextTransfer = false
        guard let entry = model.selectedEntry else {
            note("No row selected.")
            return
        }
        if model.takesWholeStack {
            move(entry, count: entry.count)
            return
        }
        if
            let prompt = InventoryQuantityPrompt.asking(
                item: entry.item, name: entry.name, count: entry.count,
                verb: pickpocketTarget != nil && model.side == .player ? "Place"
                    : model.transferLabel
            )
        {
            if showMovieQuantity(prompt.maximum) {
                return
            }
            quantity = prompt
            note(prompt.text)
            return
        }
        move(entry, count: 1)
    }

    /// Moves `count` of `entry`. A sale the merchant cannot pay waits for a confirm.
    func move(_ entry: InventoryMenuEntry, count: Int32, acceptingLess: Bool = false) {
        ContainerMenuTransfers(owner: self).move(entry, count: count, acceptingLess: acceptingLess)
    }

    @discardableResult
    func note(_ text: String) -> String {
        noteAction(text)
        return text
    }

    // MARK: - Readout

    var snapshot: ContainerMenuControlSnapshot {
        var snapshot = ContainerMenuControlSnapshot(
            entryLines: model.active.entries.map(\.readoutLine),
            selectedIndex: model.active.selectedIndex
        )
        snapshot.preview = itemPreview.presenter.readout
        return snapshot
    }
}

/// The world reads and rules behind the container menu's deals: who trades, what a
/// pocket take does, and what a follower refuses. It holds the host, not the menu.
struct ContainerMenuDeals {
    let game: any ContainerMenuHost

    /// The merchant's chest and vendor, with the readout line. No partner when the
    /// actor does not trade now; the line then says why.
    func barterPartner(
        with actor: ReferenceKey, vendorFaction override: ReferenceKey?
    ) -> BarterOpening {
        let result = game.inventory.vendors?.counterparty(for: actor, vendorFaction: override)
            ?? .failure(.notAMerchant)
        let counterparty: BarterCounterparty
        switch result {
        case let .success(found):
            counterparty = found
        case .failure(.notAMerchant):
            let name = game.dialogueWorld.speakerLabel(for: actor)
            return BarterOpening(line: "\(name) is not a merchant.", opensEmpty: true)
        case let .failure(.chestNotResident(factionName)):
            return BarterOpening(line: "\(factionName)'s merchant chest is not streamed in.")
        case let .failure(.notTrading(factionName, reason)):
            return BarterOpening(
                line: "\(factionName) is not trading: \(reason.text).", opensEmpty: true
            )
        }
        var partner = ContainerDealPartner(
            holder: counterparty.holder,
            name: game.dialogueWorld.speakerLabel(for: actor),
            vendor: counterparty.vendor
        )
        partner.ownStock = counterparty.ownStock
        return BarterOpening(
            partner: partner, line: "Bartering with \(counterparty.vendor.factionName)."
        )
    }

    /// A living actor's own items, under the holder a corpse search uses.
    func actorPartner(of actor: ReferenceKey) -> ContainerDealPartner? {
        guard
            game.inventory.runtime != nil,
            let entry = game.streamer.referenceEntry(key: actor),
            let placed = entry.placedActor
        else { return nil }
        return ContainerDealPartner(
            holder: InventoryHolder(
                key: actor, owner: .actor(base: placed.base),
                cell: game.streamer.cellLocation(of: actor)
            ),
            name: game.dialogueWorld.speakerLabel(for: actor)
        )
    }

    /// Shows the notice of a target that caught the player lately. True when it refuses.
    func showsPocketRefusal(by actor: ReferenceKey) -> Bool {
        guard game.inventory.pickpocketing.pickpocketRefused(by: actor) else { return false }
        let text = game.mapWorld.settingTexts(PickpocketText.self)[.caughtBefore]
        game.hud.showNotification(game.dialogueWorld.speakerLabel(for: actor) + text)
        return true
    }

    /// A take from the pocket side, a place from the player side. A caught try
    /// shows the notice; the menu then closes, because the target noticed.
    func pickpocket(
        _ entry: InventoryMenuEntry, count: Int32, side: ContainerMenuModel.Side,
        target: InventoryHolder
    ) -> (text: String, result: (took: Bool, caught: Bool)) {
        // A whole number, so a chance capped at 90 still fails on 90 to 99.
        let roll = Float(Int.random(in: 0 ... 99))
        let outcome = acting(on: entry, in: side == .container ? target : .player) {
            side == .container
                ? game.inventory.pickpocketing.pickpocket(
                    (entry.item, count), named: entry.name, from: target, roll: roll
                )
                : game.inventory.pickpocketing.plant(
                    (entry.item, count), named: entry.name, into: target, roll: roll
                )
        }
        var took = false
        if case .took = outcome {
            took = true
            game.worldState.incrementMiscStat("Items Pickpocketed")
        }
        if outcome.wasCaught {
            game.hud.showNotification(game.mapWorld.settingTexts(PickpocketText.self)[.caught])
        }
        return (outcome.text, (took, outcome.wasCaught))
    }

    /// Counts the first successful take from one open set of pockets.
    func notePocketsPicked() {
        game.worldState.incrementMiscStat("Pockets Picked")
    }

    /// The chance the card shows for the selected row; nil when no `target` has open pockets.
    func shownChance(
        _ model: ContainerMenuModel, of target: ReferenceKey?, in pocket: InventoryHolder?
    ) -> Int? {
        guard target != nil, let pocket, model.mode == .container, let entry = model.selectedEntry
        else { return nil }
        let row = PocketRow(
            item: entry.item, count: entry.count, copy: entry.copy,
            move: model.side == .container ? .take : .place
        )
        return game.inventory.pickpocketing.shownChance(row, target: pocket)
    }

    /// Runs `body` on the copy the row stands for.
    private func acting<Result>(
        on entry: InventoryMenuEntry, in holder: InventoryHolder, _ body: () -> Result
    ) -> Result {
        guard let inventory = game.inventory.runtime?.inventory else { return body() }
        return inventory.acting(on: entry.copy, of: entry.item, in: holder, body)
    }

    /// Shows the follower's refusal on the HUD, and returns it. Nil when the move is allowed.
    func teammateRefusal(
        _ transfer: ContainerTransfer, _ item: FormID,
        of teammate: InventoryHolder, name: String?
    ) -> String? {
        guard
            let refusal = game.inventory.teammateTrades.teammateRefusal(
                transfer, item: item, teammate: teammate
            )
        else { return nil }
        let text = game.mapWorld.settingTexts(TeammateTradeText.self)[refusal]
        let notice = refusal == .overencumbered ? "\(name ?? "") \(text)" : text
        game.hud.showNotification(notice)
        return notice
    }

    /// Equips or unequips the row's item on the player, and returns the outcome line.
    func toggleEquip(_ entry: InventoryMenuEntry) -> String {
        guard let inventory = game.inventory.runtime?.inventory else { return equipToggle(entry) }
        return inventory.acting(on: entry.copy, of: entry.item, in: .player) { equipToggle(entry) }
    }

    private func equipToggle(_ entry: InventoryMenuEntry) -> String {
        entry.isEquipped
            ? game.inventoryWorld.run(game.inventory.equipmentChanges.unequipItem(
                entry.item,
                on: .player
            )).text
            : game.inventoryWorld.run(game.inventory.equipmentChanges.equipItem(
                entry.item,
                on: .player
            )).text
    }

    /// Runs one take, store, buy, or sell. A short merchant says so, so the menu can
    /// wait for a confirm.
    func transfer(
        _ deal: ContainerDeal, acceptingLess: Bool
    ) throws -> (text: String, merchantShort: Bool) {
        var request = ContainerTransferRequest(
            deal.transfer, item: deal.move.entry.item, name: deal.move.entry.name,
            container: deal.container, vendor: deal.vendor
        )
        request.count = deal.move.count
        request.merchant = deal.merchant
        request.acceptingLess = acceptingLess
        request.ownStock = deal.ownStock
        let trade = game.inventory.containerTrade
        let source = deal.transfer == .take || deal.transfer == .buy ? deal.container : .player
        let entry = deal.move.entry
        let outcome: TradeOutcome = if let runtime = game.inventory.runtime {
            try runtime.inventory.acting(on: entry.copy, of: entry.item, in: source) {
                try trade.transfer(request)
            }
        } else {
            try trade.transfer(request)
        }
        let text = outcome.text(texts: trade.tradeTexts)
        if case .merchantShort = outcome {
            return (text, true)
        }
        return (text, false)
    }

    func takeAll(from container: InventoryHolder) -> String {
        game.inventory.containerTrade.takeAll(from: container).text
    }
}

/// How a barter opens: its partner, or a menu with no rows, and the readout line.
struct BarterOpening {
    var partner: ContainerDealPartner?
    let line: String
    var opensEmpty = false
}

/// Whom the container menu deals with: the holder, its shown name, and, for barter,
/// the vendor.
struct ContainerDealPartner {
    let holder: InventoryHolder
    let name: String
    var vendor: Vendor?
    /// A chest vendor's own inventory, which trades beside the chest.
    var ownStock: InventoryHolder?
}

/// One move the container menu asks for: what, how many, with whom, and for barter the
/// vendor and the merchant.
struct ContainerDeal {
    let transfer: ContainerTransfer
    let move: (entry: InventoryMenuEntry, count: Int32)
    let container: InventoryHolder
    let vendor: Vendor?
    let merchant: ReferenceKey?
    var ownStock: InventoryHolder?
}
