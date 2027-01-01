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

    /// The container menu opened on `holder`. What the player takes until `visitEnded` is one
    /// theft (docs/skyrim/crime/bounty.md#what-is-a-theft).
    public func visitBegan(on holder: InventoryHolder) {
        visitEnded()
        coordinator.containerVisit = coordinator.runtime.map {
            ContainerSession(runtime: $0, container: holder)
        }
    }

    public func visitEnded() {
        coordinator.containerVisit?.reportTheft()
        coordinator.containerVisit = nil
    }

    /// Runs `takes` in the open visit of `container`, which reports its theft when it ends.
    /// Without one, the theft is reported now.
    private func taking<Result>(
        from container: InventoryHolder, in runtime: WorldItemRuntime,
        _ takes: (ContainerSession) throws -> Result
    ) rethrows -> (result: Result, bounty: Int32) {
        if let visit = coordinator.containerVisit, visit.container == container {
            return try (takes(visit), 0)
        }
        let session = ContainerSession(runtime: runtime, container: container)
        defer { session.reportTheft() }
        let result = try takes(session)
        return (result, session.reportTheft())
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
        let acceptingLess = request.acceptingLess
        guard let runtime = coordinator.runtime else { return .unavailable }
        if
            transfer == .sell && coordinator.scriptItems.isQuestItem(item)
            || transfer == .store
            && coordinator.scriptItems.keepsQuestItem(item, from: container.key)
        {
            return .questItem
        }
        switch transfer {
        case .take:
            let took = try taking(from: container, in: runtime) { session in
                try session.take(item, count: count)
                reportTaken([InventoryStack(item: item, count: count)], from: session)
            }
            return .took(item: name, bounty: took.bounty)
        case .store:
            try runtime.inventory.transfer(item, count: count, from: .player, to: container)
            return .stored(name)
        case .buy:
            let bought: BarterTransaction
            do {
                bought = try barterSession(runtime, request).buy(item, count: count)
            } catch BarterError.playerCannotAfford {
                return .tooExpensive
            }
            coordinator.storyEvents?.reportStoryEvent(.addItem(
                item, from: nil, owner: nil, how: .buy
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
            coordinator.world.noteItemSold(item)
            reportTrade(sold)
            return .sold(item: name, gold: sold.gold)
        }
    }

    public func takeAll(from container: InventoryHolder) -> ItemActionOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        do {
            return try .tookAll(taking(from: container, in: runtime) { session in
                let moved = try session.takeAll()
                reportTaken(moved, from: session)
                return moved
            }.result)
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

    /// `AIPL` per stack taken, the same for a stolen one. A living actor here is a follower
    /// who trades, because pickpocketing does not use this path.
    func reportTaken(_ stacks: [InventoryStack], from session: ContainerSession) {
        let container = session.container.key
        let crime = coordinator.runtime?.crime
        let owner: ReferenceKey?
        var how = StoryAcquireType.container
        if case .actor = session.container.owner {
            let isDead = coordinator.world.isDead(container)
            how = isDead ? .deadBody : .container
            owner = isDead ? crime?.storyActor(sharingBaseOf: container) ?? container : container
        } else {
            owner = session.ownership.owner.flatMap { crime?.storyActor(of: $0) }
        }
        for stack in stacks {
            coordinator.storyEvents?.reportStoryEvent(.addItem(
                stack.item, from: container, owner: owner, how: how
            ))
        }
    }
}
