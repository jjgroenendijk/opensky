// A follower's trade: its starting outfit stays with it, and it carries no more than
// its `CarryWeight`. UESP "Skyrim:Followers". See docs/skyrim/items/barter.md#a-followers-trade.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface

/// What the rule knows about one item moving to or from a follower.
nonisolated public struct TeammateTradeFacts: Equatable, Sendable {
    /// The follower's carried weight before the move.
    public var carriedWeight: Float = 0
    /// The weight the move adds to the follower.
    public var addedWeight: Float = 0
    /// The follower's `CarryWeight`. Nil without actor values, which refuses nothing.
    public var capacity: Float?

    public init() {}
}

nonisolated public enum TeammateTradeRule {
    /// The refusal of a move whose weight `facts` holds, or nil to let it through. A take is
    /// never refused: the trade list hides the outfit's copies, and the game shows no message.
    public static func refusal(_ transfer: ContainerTransfer, _ facts: TeammateTradeFacts)
        -> TeammateTradeText?
    {
        switch transfer {
        case .take, .buy, .sell:
            nil
        case .store:
            facts.capacity.map { facts.carriedWeight + facts.addedWeight > $0 } == true
                ? .overencumbered : nil
        }
    }
}

extension InventoryCoordinator.TeammateTrades {
    /// The refusal of moving `count` of `item` to or from the follower `teammate`.
    public func teammateRefusal(
        _ transfer: ContainerTransfer, item: FormID, count: Int32, teammate: InventoryHolder
    ) -> TeammateTradeText? {
        guard let inventory = coordinator.runtime?.inventory else { return nil }
        var facts = TeammateTradeFacts()
        facts.carriedWeight = inventory.carriedWeight(of: teammate)
        facts.addedWeight = (inventory.baselines.items.definition(item)?.weight ?? 0) * Float(count)
        facts.capacity = coordinator.world.carryWeight(of: teammate.key)
        return TeammateTradeRule.refusal(transfer, facts)
    }

    /// Takes everything but the follower's starting outfit.
    public func takeAllFromTeammate(_ teammate: InventoryHolder) -> ItemActionOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        let session = ContainerSession(runtime: runtime, container: teammate)
        defer { session.reportTheft() }
        var moved: [InventoryStack] = []
        var seen: Set<FormID> = []
        do {
            for stack in runtime.inventory.inventory(of: teammate).stacks
                where seen.insert(stack.item).inserted
            {
                let carried = runtime.inventory.count(of: stack.item, in: teammate)
                let count = carried - outfitCount(of: stack.item, on: teammate)
                guard count > 0 else { continue }
                try session.take(stack.item, count: count)
                moved.append(InventoryStack(item: stack.item, count: count))
            }
        } catch {
            return .failed(action: "Take all", reason: String(describing: error))
        }
        coordinator.containerTrade.reportTaken(moved, from: session)
        for stack in moved where redress(teammate, after: stack.item) {
            break
        }
        return .tookAll(moved)
    }

    /// The held copies of each item that the follower's default outfit gave it.
    public func teammateOutfit(of teammate: InventoryHolder) -> [FormID: Int32] {
        guard
            let inventory = coordinator.runtime?.inventory,
            let outfit = inventory.outfit(.worn, of: teammate)
        else { return [:] }
        return inventory.outfitPieces(outfit, of: teammate)
    }

    /// The gear routine after `item` moved between the player and `teammate`. Only armour or
    /// a weapon that is not bound runs it. False when nothing ran.
    @discardableResult
    public func redress(_ teammate: InventoryHolder, after item: FormID) -> Bool {
        guard coordinator.gearRoutine.isTradedGear(item) else { return false }
        coordinator.gearRoutine.run(on: teammate, isTeammate: true)
        return true
    }

    /// The gear routine after a gift moved `item` between the player and `actor`, which wore
    /// `wornBefore`. A teammate dresses again; another actor only takes its next best weapon.
    public func giftMoved(
        _ item: FormID, with actor: InventoryHolder, giving: Bool, wornBefore: [FormID]
    ) {
        coordinator.gearRoutine.itemsMoved(
            [item], from: giving ? .player : actor, to: giving ? actor : .player,
            wornBefore: giving ? [] : wornBefore
        )
    }

    /// Dresses each actor of `keys` that wears nothing, as its cell loads.
    public func dressBareActors(_ keys: [ReferenceKey]) {
        coordinator.gearRoutine.dressBare(keys)
    }

    private func outfitCount(of item: FormID, on teammate: InventoryHolder) -> Int32 {
        teammateOutfit(of: teammate)[item] ?? 0
    }
}
