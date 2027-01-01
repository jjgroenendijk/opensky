// The moves that clear or carry stolen marks: a trade both ways, a give-back, and an arrest.
// See docs/skyrim/items/barter.md and docs/skyrim/items/item-copies.md#owners.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldState

extension InventoryRuntime {
    /// Moves items both ways at once: `first` gives `given` and receives `taken`, as
    /// a barter does. Both results are computed before either write, so a sale the
    /// merchant cannot pay for writes nothing. A zero leg is skipped. `laundering`
    /// makes both legs arrive honest, as a fence or vendor does.
    /// - Throws: `InventoryError.sameHolder`, plus the inventory arithmetic errors.
    public func exchange(
        giving given: (item: FormID, amount: Int32),
        taking taken: (item: FormID, amount: Int32),
        from first: InventoryHolder,
        to second: InventoryHolder,
        laundering: Bool = false
    ) throws {
        guard first.key != second.key else {
            throw InventoryError.sameHolder(first.key)
        }
        let before = (
            giver: inventoryBeforeMove(given.amount, of: given.item, in: first),
            receiver: inventoryBeforeMove(taken.amount, of: taken.item, in: second)
        )
        var (giver, receiver) = before
        let owners: ItemMoveOwners = laundering ? .cleared : .kept
        let gift = leg(given, from: (first, before.giver), to: second, owners: owners)
        let payment = leg(taken, from: (second, before.receiver), to: first, owners: owners)
        if let gift {
            giver = try giver.removing(
                given.item, count: given.amount, owner: first.key, split: gift.split
            )
            receiver = try receiver.adding(
                given.item, split: gift.arriving.split, owner: second.key
            )
        }
        if let payment {
            receiver = try receiver.removing(
                taken.item, count: taken.amount, owner: second.key, split: payment.split
            )
            giver = try giver.adding(
                taken.item, split: payment.arriving.split, owner: first.key
            )
        }
        store.set(giver, for: first.key, in: first.cell)
        store.set(receiver, for: second.key, in: second.cell)
        if let gift {
            moveCopies(gift, of: given.item, from: (first, before.giver), to: (
                second, before.receiver
            ))
        }
        if let payment {
            moveCopies(payment, of: taken.item, from: (second, before.receiver), to: (
                first, before.giver
            ))
        }
    }

    /// The copies one side of an exchange gives, as they leave and as they arrive.
    private struct ExchangeLeg {
        let copies: [ItemCopy]
        let split: StolenSplit
        let arriving: (copies: [ItemCopy], split: StolenSplit)
    }

    /// Nil when nothing goes this way.
    private func leg(
        _ goods: (item: FormID, amount: Int32),
        from source: (holder: InventoryHolder, state: ReferenceInventoryState),
        to destination: InventoryHolder, owners: ItemMoveOwners
    ) -> ExchangeLeg? {
        guard goods.amount > 0 else { return nil }
        let copies = leavingCopies(goods.amount, of: goods.item, in: source.holder)
        let split = split(of: copies, goods.item, in: source.holder, state: source.state)
        return ExchangeLeg(
            copies: copies, split: split,
            arriving: arriving((copies, split), of: goods.item, to: destination, owners: owners)
        )
    }

    /// The copy half of one exchange leg, with each side's inventory before the exchange.
    private func moveCopies(
        _ leg: ExchangeLeg, of item: FormID,
        from source: (holder: InventoryHolder, before: ReferenceInventoryState),
        to destination: (holder: InventoryHolder, before: ReferenceInventoryState)
    ) {
        recopy(
            item, in: source.holder, before: source.before.count(of: item), leaving: leg.copies
        )
        recopy(
            item, in: destination.holder, before: destination.before.count(of: item),
            arriving: leg.arriving.copies
        )
    }

    @discardableResult
    public func clearStolen(_ item: FormID, count: Int32, in holder: InventoryHolder) -> Int32 {
        let before = judgedInventory(of: holder)
        let cleared = min(max(0, count), before.stolenCount(of: item))
        guard cleared > 0 else { return 0 }
        let leaving = stolenCopiesFirst(cleared, of: item, in: holder)
        store.set(
            before.clearingStolen(item, count: cleared), for: holder.key, in: holder.cell
        )
        recopy(
            item, in: holder, before: before.count(of: item), leaving: leaving,
            arriving: leaving.map(\.unowned)
        )
        return cleared
    }

    /// Moves every stolen copy `source` holds into `destination`, its owner still on it, as
    /// an arrest does. All or nothing.
    /// - Returns: the stacks that moved, empty when nothing was stolen.
    /// - Throws: `InventoryError.sameHolder`, `InventoryError.countOverflow`.
    @discardableResult
    public func confiscateStolen(
        from source: InventoryHolder,
        to destination: InventoryHolder
    ) throws -> [InventoryStack] {
        guard source.key != destination.key else {
            throw InventoryError.sameHolder(source.key)
        }
        let sourceBefore = judgedInventory(of: source)
        let (remaining, taken) = sourceBefore.removingStolen()
        guard !taken.isEmpty else { return [] }
        let receiverBefore = inventory(of: destination)
        var receiver = receiverBefore
        for stack in taken {
            receiver = try receiver.adding(
                stack.item, count: stack.count, owner: destination.key, stolen: true
            )
        }
        let moving = taken.map { stolenCopiesFirst($0.count, of: $0.item, in: source) }
        store.set(remaining, for: source.key, in: source.cell)
        store.set(receiver, for: destination.key, in: destination.cell)
        for (stack, moved) in zip(taken, moving) {
            recopy(
                stack.item, in: source, before: sourceBefore.count(of: stack.item), leaving: moved
            )
            recopy(
                stack.item, in: destination, before: receiverBefore.count(of: stack.item),
                arriving: moved
            )
        }
        return taken
    }
}
