// A follower's trade: its starting outfit stays with it, and it carries no more than
// its `CarryWeight`. UESP "Skyrim:Followers". See docs/skyrim/items/barter.md#a-followers-trade.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldState

/// What the rule knows about one item moving to or from a follower.
nonisolated public struct TeammateTradeFacts: Equatable, Sendable {
    /// The follower's carried weight before the move.
    public var carriedWeight: Float = 0
    /// The weight of one piece of the item.
    public var pieceWeight: Float = 0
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
            fitting(1, facts) == 0 ? .overencumbered : nil
        }
    }

    /// How many of `count` pieces the follower can still carry. A weightless item always fits.
    public static func fitting(_ count: Int32, _ facts: TeammateTradeFacts) -> Int32 {
        guard let capacity = facts.capacity, facts.pieceWeight > 0 else { return count }
        let room = ((capacity - facts.carriedWeight) / facts.pieceWeight).rounded(.down)
        return room >= Float(count) ? count : max(0, Int32(room))
    }
}

extension InventoryCoordinator.TeammateTrades {
    /// The refusal of moving `item` to or from the follower `teammate`.
    public func teammateRefusal(
        _ transfer: ContainerTransfer, item: FormID, teammate: InventoryHolder
    ) -> TeammateTradeText? {
        facts(of: item, teammate: teammate).flatMap { TeammateTradeRule.refusal(transfer, $0) }
    }

    /// How many of `count` pieces of `item` the follower `teammate` can still carry.
    public func teammateRoom(
        for item: FormID, count: Int32, teammate: InventoryHolder
    ) -> Int32 {
        facts(of: item, teammate: teammate).map { TeammateTradeRule.fitting(count, $0) } ?? count
    }

    private func facts(of item: FormID, teammate: InventoryHolder) -> TeammateTradeFacts? {
        guard let inventory = coordinator.runtime?.inventory else { return nil }
        var facts = TeammateTradeFacts()
        facts.carriedWeight = inventory.carriedWeight(of: teammate)
        facts.pieceWeight = inventory.baselines.items.weight(of: item)
        facts.capacity = coordinator.world.carryWeight(of: teammate.key)
        return facts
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

    /// A reset gave `actor` its first inventory back. A teammate then picks its armour; any
    /// other actor wears that inventory's outfit already.
    public func actorReset(_ actor: ReferenceKey) {
        if coordinator.world.isPlayerTeammate(actor) {
            coordinator.waitingToDress.insert(actor)
        }
    }

    /// Dresses the actors that waited for the next refresh of their model.
    public func dressWaitingActors() -> [InventoryCommand] {
        coordinator.gearRoutine.dressWaiting().map(InventoryCommand.equipmentChanged)
    }

    /// The world state is that of a save now, and its cells load next.
    public func saveLoadBegan() {
        guard let store = coordinator.runtime?.store else { return }
        coordinator.bareInLoadingSave = Set(store.sortedDirtyKeys().filter {
            store.component(ReferenceInventoryState.self, for: $0)?.equipped.isEmpty == true
        })
    }

    public func saveLoadEnded() {
        coordinator.bareInLoadingSave = []
    }

    /// Dresses each actor of `keys` that wears nothing, as its cell loads.
    public func dressBareActors(_ keys: [ReferenceKey]) {
        coordinator.gearRoutine.dressBare(keys)
    }
}
