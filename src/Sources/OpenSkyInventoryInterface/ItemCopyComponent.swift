// Item copies as a world-state component: per item, the copies that differ from the
// record, each with its temper level, trapped soul, enchantment charge, and made
// enchantment. Copies beyond the list are plain. What a copy holds belongs to it, so a
// move takes it along. See docs/skyrim/items/item-copies.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// The quest a quest alias bound to a copy: it fills in the text tokens of a book and names
/// the item. See docs/skyrim/ui/books.md#the-text-the-movie-gets.
nonisolated public struct ItemQuestText: Hashable, Sendable {
    /// The `MESG` the display name starts from; nil starts from the item's own name.
    public var message: FormID?
    public var quest: FormID
    /// The quest's run the data belongs to.
    public var run: UInt32

    public init(message: FormID?, quest: FormID, run: UInt32) {
        self.message = message
        self.quest = quest
        self.run = run
    }
}

/// One copy of an item, as far as it differs from its record.
nonisolated public struct ItemCopy: Hashable, Sendable {
    /// The temper quality level; 0 is untempered.
    public var level: Int32
    /// The `SoulLevel` raw value a soul gem copy holds; 0 is the record's own soul.
    public var soul: UInt8
    /// The enchantment charge left; nil is the full charge.
    public var charge: Float?
    /// The `ENCH` an enchanting table put on this copy.
    public var enchantment: FormID?
    /// The name typed at the enchanter; nil shows the record's name.
    public var name: String?
    /// The poison on this weapon copy and the hits it has left.
    public var poison: WeaponPoison?
    /// The quest text data the copy's reference had when it was picked up.
    public var questText: ItemQuestText?
    /// The owner of this copy itself, such as a container entry's `COED`.
    public var owner: ItemOwner?
    /// The reference this copy was, so a script can still name it.
    public var reference: ItemReference?
    /// Names the script instances of this copy. The units of one stack share it. Nil for a copy
    /// without instances (docs/skyrim/scripting/script-lifetime.md#stacks).
    public var script: ReferenceKey?
    /// The `OTFT` that made this copy. A new outfit destroys the copies of the old one.
    public var outfit: FormID?
    /// The copy the player last picked from a menu row. It sorts first, so an equip
    /// wears it.
    public var isChosen = false

    public init(
        level: Int32 = 0,
        soul: UInt8 = 0,
        charge: Float? = nil,
        enchantment: FormID? = nil
    ) {
        self.level = max(0, level)
        self.soul = soul
        self.charge = charge.map { $0.isFinite ? max(0, $0) : 0 }
        self.enchantment = enchantment
    }

    public static let plain = ItemCopy()

    public var isPlain: Bool {
        self == .plain
    }

    /// This copy with the menu's choice mark cleared, as a move hands it on.
    public var unchosen: ItemCopy {
        var copy = self
        copy.isChosen = false
        return copy
    }

    /// This copy with no owner, as gold for the player and laundered goods are.
    public var unowned: ItemCopy {
        var copy = self
        copy.owner = nil
        return copy
    }

    /// What a menu row shows of this copy: two copies of one kind share a row.
    public var kind: ItemCopy {
        var copy = unchosen
        copy.reference = nil
        copy.script = nil
        copy.outfit = nil
        return copy
    }

    /// Best first: the chosen copy, then higher temper, then a made enchantment, then a
    /// bigger soul. The other facts do not count, so a hit does not hand the
    /// equipped role to another copy; the sort is stable, so ties keep their stored order.
    static func isBefore(_ lhs: ItemCopy, _ rhs: ItemCopy) -> Bool {
        if lhs.isChosen != rhs.isChosen {
            return lhs.isChosen
        }
        if lhs.level != rhs.level {
            return lhs.level > rhs.level
        }
        let left = lhs.enchantment.map { UInt64($0.rawValue) + 1 } ?? 0
        let right = rhs.enchantment.map { UInt64($0.rawValue) + 1 } ?? 0
        if left != right {
            return left > right
        }
        return lhs.soul > rhs.soul
    }
}

/// One owner's copies that differ from their record.
nonisolated public struct ItemCopyState: WorldStateComponent, Sendable {
    /// Distinct copies per item, the newest last.
    public private(set) var copies: [UInt32: [ItemCopy]]

    public static var componentKind: WorldStateComponentKind {
        .itemCopies
    }

    public init(copies: [UInt32: [ItemCopy]] = [:]) {
        self.copies = copies
            .mapValues { $0.filter { !$0.isPlain } }
            .filter { !$0.value.isEmpty }
    }

    /// Copies that differ only in temper level.
    public init(levels: [UInt32: [Int32]]) {
        self.init(copies: levels.mapValues { $0.map { ItemCopy(level: $0) } })
    }

    public var isEmpty: Bool {
        copies.isEmpty
    }

    /// The tempered levels per item, as the level-only save chunk stores them.
    public var levels: [UInt32: [Int32]] {
        copies.mapValues { $0.map(\.level).filter { $0 > 0 } }
            .filter { !$0.value.isEmpty }
    }

    /// Each held copy of `item`, best first. Copies beyond the list are plain.
    public func copies(of item: FormID, held: Int32) -> [ItemCopy] {
        units(of: item, held: held).sorted(by: ItemCopy.isBefore)
    }

    /// Each held copy of `item` in the order they came, then the plain ones.
    func units(of item: FormID, held: Int32) -> [ItemCopy] {
        let count = Int(max(0, held))
        let distinct = Array((copies[item.rawValue] ?? []).prefix(count))
        return distinct + Array(repeating: .plain, count: count - distinct.count)
    }

    /// The level of each held copy of `item`, highest first.
    public func levels(of item: FormID, held: Int32) -> [Int32] {
        copies(of: item, held: held).map(\.level)
    }

    /// The best held copy, which is the one an equip picks.
    public func bestCopy(of item: FormID, held: Int32) -> ItemCopy? {
        copies(of: item, held: held).first
    }

    public func bestLevel(of item: FormID, held: Int32) -> Int32 {
        // A plain copy has level 0.
        copies[item.rawValue] == nil ? 0 : bestCopy(of: item, held: held)?.level ?? 0
    }

    /// This state with the first held copy of `item` that `matches` changed by `edit`.
    /// Nil when no held copy matches.
    public func editing(
        _ item: FormID,
        held: Int32,
        where matches: (ItemCopy) -> Bool,
        _ edit: (inout ItemCopy) -> Void
    ) -> ItemCopyState? {
        guard let target = copies(of: item, held: held).first(where: matches) else { return nil }
        var units = units(of: item, held: held)
        guard let index = units.firstIndex(of: target) else { return nil }
        edit(&units[index])
        var updated = copies
        updated[item.rawValue] = units
        return ItemCopyState(copies: updated)
    }

    /// This state with only the copy of `item` that `pick` finds in the held ones marked
    /// chosen. Unchanged when it finds none.
    public func choosing(
        _ item: FormID, held: Int32, _ pick: ([ItemCopy]) -> ItemCopy?
    ) -> ItemCopyState {
        var units = units(of: item, held: held).map(\.unchosen)
        guard let target = pick(units), let index = units.firstIndex(of: target) else {
            return self
        }
        units[index].isChosen = true
        var updated = copies
        updated[item.rawValue] = units
        return ItemCopyState(copies: updated)
    }

    /// The different `script` keys of the held copies of `item`.
    public func scripts(of item: FormID, held: Int32) -> Set<ReferenceKey> {
        Set(units(of: item, held: held).compactMap(\.script))
    }

    /// This state with one of `keys` on each held copy of `item` that has none, plain copies
    /// first.
    public func addingScripts(
        _ keys: [ReferenceKey], to item: FormID, held: Int32
    ) -> ItemCopyState {
        var units = units(of: item, held: held)
        let free = units.indices.filter { units[$0].script == nil }
        let ordered = free.filter { units[$0].unchosen.isPlain }
            + free.filter { !units[$0].unchosen.isPlain }
        for (index, key) in zip(ordered, keys) {
            units[index].script = key
        }
        var updated = copies
        updated[item.rawValue] = units
        return ItemCopyState(copies: updated)
    }

    /// This state with no script key on the copies of `item`.
    public func removingScripts(of item: FormID) -> ItemCopyState {
        var updated = copies
        updated[item.rawValue] = copies[item.rawValue]?.map { copy in
            var copy = copy
            copy.script = nil
            return copy
        }
        return ItemCopyState(copies: updated)
    }

    /// This state with one held copy of `item` at level `from` raised to `to`.
    public func improving(_ item: FormID, held: Int32, from: Int32, to: Int32) -> ItemCopyState? {
        editing(item, held: held, where: { $0.level == from }, { $0.level = to })
    }

    /// This state after exactly the `leaving` copies left the `held` ones. Units left behind
    /// in a stack that some units left lose their scripts, which go with the leaving ones.
    public func removing(_ leaving: [ItemCopy], of item: FormID, held: Int32) -> ItemCopyState {
        var units = units(of: item, held: held)
        for copy in leaving {
            if let index = units.lastIndex(where: { $0.unchosen == copy.unchosen }) {
                units.remove(at: index)
            }
        }
        let gone = Set(leaving.compactMap(\.script))
        for index in units.indices where units[index].script.map(gone.contains) == true {
            units[index].script = nil
        }
        var updated = copies
        updated[item.rawValue] = units
        return ItemCopyState(copies: updated)
    }

    /// This state after `arriving` copies join the `held` copies of `item`.
    public func giving(_ arriving: [ItemCopy], of item: FormID, held: Int32) -> ItemCopyState {
        var updated = copies
        updated[item.rawValue] = units(of: item, held: held) + arriving
        return ItemCopyState(copies: updated)
    }
}

nonisolated extension WorldStateComponentKind {
    /// Separate from `inventory`, because takes and drops rewrite that component and
    /// carry no copy state.
    public static let itemCopies = Self(
        rawValue: "itemCopies", order: 30, affectsCellBuild: false
    )
}
