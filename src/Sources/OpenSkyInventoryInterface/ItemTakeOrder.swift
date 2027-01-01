// Which copies of an item leave first in a move
// (docs/skyrim/items/inventory-state.md#what-removeitem-accepts).

public import OpenSkyFormatsESM

nonisolated public struct ItemTakeOrder: Equatable, Sendable {
    /// The copy of the menu row the move started from. Its row's copies leave first.
    public var row: ItemCopy?
    /// A give, take, trade, or drop in a menu: the newest separate copy of the row leaves
    /// before the row's plain units.
    public var isMenuMove = false
    /// How many copies are worn. They leave last.
    public var worn = 0

    public init(row: ItemCopy? = nil, isMenuMove: Bool = false, worn: Int = 0) {
        self.row = row
        self.isMenuMove = isMenuMove
        self.worn = worn
    }

    /// `units` with the one that leaves first in front. `units` holds the oldest first.
    func sorted(_ units: [ItemCopy], count: Int) -> [ItemCopy] {
        order(of: units, count: count).map { units[$0] }
    }

    /// Whether the first `count` copies to leave hold a worn one.
    func takesWorn(_ units: [ItemCopy], count: Int) -> Bool {
        let best = units.indices.sorted { ItemCopy.isBefore(units[$0], units[$1]) }
        let worn = best.prefix(worn)
        return order(of: units, count: count).prefix(count).contains(where: worn.contains)
    }

    private func order(of units: [ItemCopy], count: Int) -> [Int] {
        // The best copy is the worn one. `sorted` is stable, so ties keep their order.
        let best = units.indices.sorted { ItemCopy.isBefore(units[$0], units[$1]) }
        let worn = Array(best.prefix(worn))
        let free = units.indices.reversed().filter { !worn.contains($0) }
        let plain = free.filter { units[$0].unchosen.isPlain }
        let base = plain + free.filter { !units[$0].unchosen.isPlain } + worn.reversed()
        guard let row else { return base }
        let first = isMenuMove
            ? menuCopy(of: row, in: units, worn: worn, count: count)
            : base.filter { units[$0].unchosen == row.unchosen }
            + base.filter { units[$0].unchosen != row.unchosen && units[$0].kind == row.kind }
        return first + base.filter { !first.contains($0) }
    }

    /// The stack of the row's newest separate copy. None when it is smaller than the amount,
    /// or is worn while the row has more units: then the base form's order counts.
    private func menuCopy(
        of row: ItemCopy, in units: [ItemCopy], worn: [Int], count: Int
    ) -> [Int] {
        let inRow = units.indices.filter { units[$0].kind == row.kind }
        guard let newest = inRow.last(where: { !units[$0].unchosen.isPlain }) else { return [] }
        let stack = units[newest].script.map { script in
            inRow.filter { units[$0].script == script }
        } ?? [newest]
        let isWorn = stack.contains(where: worn.contains)
        return stack.count < count || (isWorn && inRow.count > stack.count)
            ? [] : stack.reversed()
    }
}

nonisolated extension ItemCopyState {
    /// This state after `count` of the `held` copies of `item` leave, and each copy that left.
    public func taking(
        _ count: Int32, of item: FormID, held: Int32, order: ItemTakeOrder = ItemTakeOrder()
    ) -> (remaining: ItemCopyState, taken: [ItemCopy]) {
        let taken = order.sorted(units(of: item, held: held), count: Int(count))
            .prefix(Int(max(0, count))).map(\.unchosen)
        return (removing(taken, of: item, held: held), taken)
    }

    /// Whether `count` copies that leave in `order` hold a worn one.
    public func takesWorn(
        _ count: Int32, of item: FormID, held: Int32, order: ItemTakeOrder
    ) -> Bool {
        order.takesWorn(units(of: item, held: held), count: Int(max(0, count)))
    }
}
