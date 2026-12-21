// The container and barter menu transactions. The menu owns the selection;
// these move the items and the gold. See docs/skyrim/items/barter.md.

import OpenSkyConditions
import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyProgressionInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState

extension InventoryCoordinator.ContainerTrade {
    /// The holder a container interaction stands for, resolved the way
    /// `WorldItemRuntime.openContainer` resolves it. Nil when nothing resident
    /// holds the reference, because a made-up key would match nothing else.
    public func containerHolder(for interaction: PlacedInteraction) -> InventoryHolder? {
        guard
            coordinator.runtime != nil,
            let references = coordinator.runtime?.references,
            let entry = references.referenceEntry(formID: interaction.reference)
        else { return nil }
        return InventoryHolder(
            key: entry.key,
            owner: .container(base: interaction.base),
            cell: references.cellLocation(of: entry.key)
        )
    }

    /// Plays the container's `QNAM` close sound where it stands, when its menu closes.
    public func menuClosed(on interaction: PlacedInteraction) {
        guard interaction.action == .search, let sound = interaction.sounds?.close else { return }
        coordinator.world.playItemSound(sound, at: interaction.position)
    }

    /// Moves `count` of `item` in the direction `transfer` names. A new session per
    /// call, so a merchant nominated again mid-menu leaves nothing stale.
    /// `acceptingLess` lets a sale go through for the merchant's last gold.
    public func transfer(_ request: ContainerTransferRequest) throws -> TradeOutcome {
        let (transfer, item, count, name) = (
            request.transfer,
            request.item,
            request.count,
            request.name
        )
        let container = request.container
        let (merchant, acceptingLess) = (request.merchant, request.acceptingLess)
        guard let runtime = coordinator.runtime else { return .unavailable }
        if transfer == .store || transfer == .sell, coordinator.scriptItems.isQuestItem(item) {
            return .questItem
        }
        switch transfer {
        case .take:
            // Through the session, so a single take marks theft the same way
            // "take all" does.
            let session = ContainerSession(runtime: runtime, container: container)
            let bounty = try session.take(item, count: count)
            reportTaken([InventoryStack(item: item, count: count)], from: session)
            return .took(item: name, bounty: bounty)
        case .store:
            try runtime.inventory.transfer(item, count: count, from: .player, to: container)
            coordinator.storyEvents?.reportStoryEvent(.removeItem(
                item, reference: container.key,
                owner: ContainerSession(runtime: runtime, container: container).actorOwner,
                how: .putInContainer
            ))
            return .stored(name)
        case .buy:
            let bought: BarterTransaction
            do {
                bought = try barterSession(runtime, request).buy(item, count: count)
            } catch BarterError.playerCannotAfford {
                return .tooExpensive
            }
            coordinator.storyEvents?.reportStoryEvent(.addItem(
                item, from: container.key, owner: merchant, how: .buy
            ))
            reportTrade(bought)
            return .bought(item: name, gold: bought.gold)
        case .sell:
            let sold: BarterTransaction
            do {
                sold = try barterSession(runtime, request)
                    .sell(item, count: count, acceptingLess: acceptingLess)
            } catch let BarterError.merchantCannotAfford(price, gold) {
                return .merchantShort(price: price, gold: gold)
            }
            coordinator.storyEvents?.reportStoryEvent(.removeItem(
                item, reference: container.key, owner: merchant, how: .given
            ))
            reportTrade(sold)
            return .sold(item: name, gold: sold.gold)
        }
    }

    public func takeAll(from container: InventoryHolder) -> ItemActionOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        do {
            let session = ContainerSession(runtime: runtime, container: container)
            let moved = try session.takeAll()
            reportTaken(moved, from: session)
            return .tookAll(moved)
        } catch {
            return .failed(action: "Take all", reason: String(describing: error))
        }
    }

    private func barterSession(
        _ runtime: WorldItemRuntime, _ request: ContainerTransferRequest
    ) -> BarterSession {
        let session = BarterSession(
            runtime: runtime,
            merchant: request.container,
            pricing: barterPricing(with: request.merchant),
            rules: coordinator.vendors?.rules(for: request.vendor) ?? .unrestricted
        )
        session.ownStock = request.ownStock
        return session
    }

    /// The prices the player trades at with `merchant`: the player's live Speech skill,
    /// then the player's `Mod Buy Prices` and `Mod Sell Prices` with the merchant bound.
    public func barterPricing(with merchant: ReferenceKey?) -> BarterPricing {
        let world = coordinator.world
        let subjects = PerkEvaluationSubjects(owner: .player, target: merchant)
        let modifier = { (entryPoint: PerkEntryPoint) in
            Double(world.perkModified(
                1, at: entryPoint, on: .player, subjects: subjects, seams: ConditionContext()
            ))
        }
        return coordinator.barterPricing.trading(
            speechSkill: world.playerSpeechSkill().map(Double.init)
                ?? coordinator.barterPricing.speechSkill,
            buyModifier: modifier(.modBuyPrices),
            sellModifier: modifier(.modSellPrices)
        )
    }
}

extension InventoryCoordinator.ContainerTrade {
    /// One trade is one Speech use of one copy's value; the count and the price do not
    /// matter (docs/skyrim/progression/skill-advancement.md).
    func reportTrade(_ trade: BarterTransaction) {
        coordinator.skillUses?.reportSkillUse(SkillUseEvent(
            actor: .player, action: .barter, amount: Float(trade.unitValue)
        ))
    }

    /// `AIPL` per stack taken. A container that is an actor is a dead body here,
    /// because pickpocketing does not use this path.
    func reportTaken(_ stacks: [InventoryStack], from session: ContainerSession) {
        for stack in stacks {
            let how: StoryAcquireType = switch (
                session.ownership(of: stack.item).isTheft, session.container.owner
            ) {
            case (true, _): .steal
            case (false, .actor): .deadBody
            default: .container
            }
            coordinator.storyEvents?.reportStoryEvent(.addItem(
                stack.item, from: session.container.key, owner: session.actorOwner, how: how
            ))
        }
    }
}
