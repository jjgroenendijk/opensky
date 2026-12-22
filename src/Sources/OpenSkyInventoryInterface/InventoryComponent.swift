// Inventory as a world-state component: one owner's items once anything touched
// them. Full override: the first write stores the whole resolved baseline, so
// leveled lists need no delta math. `init` enforces two invariants: `stacks`
// sorted by FormID then stolen flag, one entry per pair, counts positive; and
// `equipped` sorted and unique. See docs/skyrim/items/inventory-state.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// One stack of identical items: a base FormID, a stolen flag, and a count. The
/// stolen flag is part of the key, because the game tracks it per copy
/// (<https://en.uesp.net/wiki/Skyrim:Crime>). Per-instance data will widen the
/// key further (docs/opensky/saves/runtime-state.md).
nonisolated public struct InventoryStack: Equatable, Sendable {
    /// Base item record: MISC, BOOK, ALCH, INGR, WEAP, AMMO or ARMO.
    public let item: FormID
    /// How many. Always strictly positive inside a `ReferenceInventoryState`.
    public let count: Int32
    /// Whether these copies were taken from somebody who owned them. "Stolen
    /// items in your inventory will be marked with the word 'Stolen', even if
    /// you were able to steal the item without being detected" (same page), so
    /// the flag follows the goods rather than the bounty.
    public let stolen: Bool

    /// Defaulted so every call site that predates crime still reads as honest
    /// goods, which is what an item nothing marked actually is.
    public init(item: FormID, count: Int32, stolen: Bool = false) {
        self.item = item
        self.count = count
        self.stolen = stolen
    }
}

/// How a removal of one item divides between honest and stolen copies.
///
/// Returned rather than inferred by the caller so a transfer can put the same
/// division back down on the other side: moving three arrows out of a stack of
/// two honest and two stolen has to arrive as two honest and one stolen, not as
/// three of whichever the destination happened to hold.
nonisolated public struct StolenSplit: Equatable, Sendable {
    public let clean: Int32
    public let stolen: Int32

    public static let none = StolenSplit(clean: 0, stolen: 0)

    public init(clean: Int32, stolen: Int32) {
        self.clean = clean
        self.stolen = stolen
    }
}

/// Failures the inventory layer reports. Every one of them is a caller mistake
/// rather than malformed input, which is why they are distinct from
/// `ESMError` — there is no file being parsed here.
nonisolated public enum InventoryError: Error, Equatable {
    /// A count that is zero or negative was passed to `add` or `remove`.
    /// Moving "minus three" items is never what a caller meant.
    case nonPositiveCount(Int32)
    /// More was removed than the owner holds. Deliberately a failure rather
    /// than a clamp: silently removing four of three items is how conservation
    /// bugs hide.
    case insufficientCount(item: FormID, owner: ReferenceKey, requested: Int32, available: Int32)
    /// The resulting stack would not fit in `Int32`.
    case countOverflow(item: FormID, owner: ReferenceKey)
    /// A transfer whose source and destination are the same owner.
    case sameHolder(ReferenceKey)
}

/// Every item one owner holds, plus which of them are equipped.
nonisolated public struct ReferenceInventoryState: WorldStateComponent, Sendable {
    /// Stacks sorted by item FormID and then by the stolen flag, one per
    /// (item, stolen) pair, counts positive.
    public private(set) var stacks: [InventoryStack]
    /// Equipped base FormIDs, sorted ascending and unique. Storage only;
    /// `EquipmentRuntime` arbitrates slots.
    public private(set) var equipped: [FormID]
    /// The default outfit a script set with `SetOutfit`, which replaces the base's `DOFT`.
    public var outfit: FormID?
    /// The sleep outfit a script set. Stored only: the game never wears one
    /// (docs/skyrim/items/inventory-state.md).
    public var sleepOutfit: FormID?
    /// The weapon in the left hand, an item of `equipped`. Nil when the left hand holds no
    /// weapon, or when a second weapon is only worn by a baseline outfit.
    public private(set) var leftHand: LeftHandHold?

    /// Nothing held and nothing equipped, which is also the player's baseline.
    public static let empty = ReferenceInventoryState()

    public static var componentKind: WorldStateComponentKind {
        .inventory
    }

    /// Normalizes on the way in: duplicate items merge, non-positive counts
    /// drop out, and both arrays come out sorted. A merge that would overflow
    /// `Int32` saturates rather than throwing — this initializer is also the
    /// save decoder's entry point, and a corrupt file must degrade rather than
    /// fail the whole load, while the mutation API above refuses the same
    /// arithmetic outright.
    public init(
        stacks: [InventoryStack] = [], equipped: [FormID] = [],
        outfit: FormID? = nil, sleepOutfit: FormID? = nil, leftHand: LeftHandHold? = nil
    ) {
        self.outfit = outfit
        self.sleepOutfit = sleepOutfit
        var merged: [StackKey: Int32] = [:]
        // `signum()` rather than a comparison against zero: a stack count is a
        // quantity, not a collection size, so the lint rule that rewrites
        // `count > 0` into `isEmpty` would be rewriting the wrong thing.
        for stack in stacks where stack.count.signum() == 1 {
            let key = StackKey(item: stack.item.rawValue, stolen: stack.stolen)
            let running = Int64(merged[key] ?? 0) + Int64(stack.count)
            merged[key] = Int32(clamping: running)
        }
        self.stacks = merged.keys.sorted().compactMap { key in
            guard let count = merged[key] else { return nil }
            return InventoryStack(item: FormID(key.item), count: count, stolen: key.stolen)
        }
        self.equipped = Set(equipped.map(\.rawValue)).sorted().map(FormID.init(stored:))
        self.leftHand = Self.normalized(leftHand, equipped: self.equipped, stacks: self.stacks)
    }

    /// The hold only names a worn item, and a pair needs two copies.
    private static func normalized(
        _ hold: LeftHandHold?, equipped: [FormID], stacks: [InventoryStack]
    ) -> LeftHandHold? {
        guard let hold, equipped.contains(hold.item) else { return nil }
        let held = stacks.reduce(Int64(0)) { $0 + ($1.item == hold.item ? Int64($1.count) : 0) }
        // A pair with one copy left keeps it in the right hand, as a removal does.
        return hold.paired && held < 2 ? nil : hold
    }

    /// The compound stack key: base form, then honest before stolen. Ordering
    /// is total so a snapshot of two stores that reached the same end state
    /// stays byte-identical.
    private struct StackKey: Hashable, Comparable {
        let item: UInt32
        let stolen: Bool

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.item == rhs.item ? (!lhs.stolen && rhs.stolen) : lhs.item < rhs.item
        }
    }

    // MARK: - Reading

    var isEmpty: Bool {
        stacks.isEmpty && equipped.isEmpty && outfit == nil && sleepOutfit == nil
            && leftHand == nil
    }

    /// How many of `item` the owner holds, honest and stolen copies together;
    /// 0 when it holds none.
    ///
    /// The total rather than one flavour, because that is what every question
    /// that predates crime means by "how many do I have" — a quest that wants
    /// five ingots does not care where they came from.
    public func count(of item: FormID) -> Int32 {
        Int32(clamping: stacks.reduce(Int64(0)) { $0 + ($1.item == item ? Int64($1.count) : 0) })
    }

    /// How many of `item` the owner holds with exactly this stolen flag.
    public func count(of item: FormID, stolen: Bool) -> Int32 {
        stacks.first { $0.item == item && $0.stolen == stolen }?.count ?? 0
    }

    /// How many stolen copies of `item` the owner holds, which is what a
    /// merchant refusing hot goods and a "Stolen" marker both read.
    public func stolenCount(of item: FormID) -> Int32 {
        count(of: item, stolen: true)
    }

    /// Whether any copy of `item` here is stolen, which is what an inventory
    /// row's marker shows.
    func isStolen(_ item: FormID) -> Bool {
        stolenCount(of: item) > 0
    }

    /// How a removal of `count` of `item` divides between honest and stolen copies.
    /// Honest copies go first, unless `stolenFirst`. Clamped to what is held.
    public func split(
        taking count: Int32, of item: FormID, stolenFirst: Bool = false
    ) -> StolenSplit {
        guard count > 0 else { return .none }
        guard stolenFirst else {
            let clean = min(count, self.count(of: item, stolen: false))
            return StolenSplit(clean: clean, stolen: min(count - clean, stolenCount(of: item)))
        }
        let stolen = min(count, stolenCount(of: item))
        let clean = min(count - stolen, self.count(of: item, stolen: false))
        return StolenSplit(clean: clean, stolen: stolen)
    }

    /// Total number of individual items across every stack.
    ///
    /// `Int` rather than `Int32`, because a conservation test sums this across
    /// owners and the sum of two valid inventories can exceed a single stack's
    /// range.
    public var totalCount: Int {
        stacks.reduce(0) { $0 + Int($1.count) }
    }

    public func isEquipped(_ item: FormID) -> Bool {
        equipped.contains(item)
    }

    // MARK: - Stack arithmetic

    /// This inventory with `count` more of `item`, honest unless `stolen` says
    /// otherwise.
    ///
    /// - Throws: `InventoryError.nonPositiveCount` for a count of zero or less,
    ///   `InventoryError.countOverflow` when the stack would leave `Int32`.
    public func adding(
        _ item: FormID,
        count: Int32,
        owner: ReferenceKey,
        stolen: Bool = false
    ) throws -> Self {
        guard count > 0 else { throw InventoryError.nonPositiveCount(count) }
        let total = Int64(self.count(of: item, stolen: stolen)) + Int64(count)
        guard total <= Int64(Int32.max) else {
            throw InventoryError.countOverflow(item: item, owner: owner)
        }
        return replacing(item, stolen: stolen, with: Int32(total))
    }

    /// This inventory with `split` more of `item`: its honest copies honest and
    /// its stolen ones stolen.
    ///
    /// The counterpart of `split(taking:of:)`, so a transfer puts down exactly
    /// the division it picked up.
    public func adding(_ item: FormID, split: StolenSplit, owner: ReferenceKey) throws -> Self {
        var result = self
        if split.clean > 0 {
            result = try result.adding(item, count: split.clean, owner: owner, stolen: false)
        }
        if split.stolen > 0 {
            result = try result.adding(item, count: split.stolen, owner: owner, stolen: true)
        }
        return result
    }

    /// This inventory with `count` fewer of `item`, spending honest copies
    /// first unless `split` says how many of each go, and dropping each stack
    /// as it reaches zero.
    ///
    /// - Throws: `InventoryError.nonPositiveCount` for a count of zero or less,
    ///   `InventoryError.insufficientCount` when the owner holds fewer.
    public func removing(
        _ item: FormID, count: Int32, owner: ReferenceKey, split wanted: StolenSplit? = nil
    ) throws -> Self {
        guard count > 0 else { throw InventoryError.nonPositiveCount(count) }
        let available = self.count(of: item)
        guard available >= count else {
            throw InventoryError.insufficientCount(
                item: item, owner: owner, requested: count, available: available
            )
        }
        let honest = self.count(of: item, stolen: false)
        let stolen = wanted.map { min(max($0.stolen, count - honest), stolenCount(of: item)) }
        let split = stolen.map { StolenSplit(clean: count - $0, stolen: $0) }
            ?? split(taking: count, of: item)
        var result = self
        if split.clean > 0 {
            result = result.replacing(
                item, stolen: false, with: self.count(of: item, stolen: false) - split.clean
            )
        }
        if split.stolen > 0 {
            result = result.replacing(
                item, stolen: true, with: self.count(of: item, stolen: true) - split.stolen
            )
        }
        // Nothing can stay worn once none of it is held, and a pair needs two copies:
        // the right hand keeps the last one.
        if result.count(of: item) == 0 {
            result.equipped.removeAll { $0 == item }
        }
        if let hold = result.leftHand, hold.item == item {
            let remaining = result.count(of: item)
            if remaining == 0 || (hold.paired && remaining < 2) {
                result.leftHand = nil
            }
        }
        return result
    }

    /// This inventory with `count` of `item` re-marked stolen.
    ///
    /// The door a take out of an owned container comes through: the goods are
    /// already in hand and what changes is their standing. More than the owner
    /// holds marks everything it holds rather than throwing — this is a
    /// bookkeeping correction, not a movement, and there is nothing to conserve.
    public func markingStolen(_ item: FormID, count: Int32) -> Self {
        let moved = min(max(0, count), self.count(of: item, stolen: false))
        guard moved > 0 else { return self }
        return replacing(item, stolen: false, with: self.count(of: item, stolen: false) - moved)
            .replacing(item, stolen: true, with: self.count(of: item, stolen: true) + moved)
    }

    /// This inventory with up to `count` stolen copies of `item` no longer stolen.
    public func clearingStolen(_ item: FormID, count: Int32) -> Self {
        let moved = min(max(0, count), stolenCount(of: item))
        guard moved > 0 else { return self }
        return replacing(item, stolen: true, with: stolenCount(of: item) - moved)
            .replacing(item, stolen: false, with: self.count(of: item, stolen: false) + moved)
    }

    /// This inventory without stolen copies, plus the stolen stacks removed, as an
    /// arrest seizes them. An item equipped only in stolen copies is unequipped.
    public func removingStolen() -> (remaining: Self, taken: [InventoryStack]) {
        let taken = stacks.filter(\.stolen)
        guard !taken.isEmpty else { return (self, []) }
        let kept = stacks.filter { !$0.stolen }
        let held = Set(kept.map(\.item))
        let remaining = ReferenceInventoryState(
            stacks: kept,
            equipped: equipped.filter { held.contains($0) },
            outfit: outfit,
            sleepOutfit: sleepOutfit,
            leftHand: leftHand
        )
        return (remaining, taken)
    }

    // MARK: - Equipped set

    /// This inventory with `item` marked equipped. Equipping something already
    /// equipped changes nothing.
    public func equipping(_ item: FormID) -> Self {
        var result = self
        result.equipped = Set(equipped.map(\.rawValue))
            .union([item.rawValue])
            .sorted()
            .map(FormID.init(stored:))
        return result
    }

    /// This inventory with `item` no longer equipped, in either hand.
    public func unequipping(_ item: FormID) -> Self {
        var result = self
        result.equipped = equipped.filter { $0 != item }
        if leftHand?.item == item {
            result.leftHand = nil
        }
        return result
    }

    /// This inventory with the whole equipped set replaced, normalized the same
    /// way `init` normalizes it. The left hand keeps its item while it stays worn.
    public func settingEquipped(_ items: [FormID]) -> Self {
        settingEquipped(items, leftHand: leftHand)
    }

    /// This inventory with the equipped set and the left hand replaced together.
    public func settingEquipped(_ items: [FormID], leftHand: LeftHandHold?) -> Self {
        ReferenceInventoryState(
            stacks: stacks, equipped: items, outfit: outfit, sleepOutfit: sleepOutfit,
            leftHand: leftHand
        )
    }

    // MARK: - Private

    /// This inventory with one flavour of `item`'s stack set to exactly
    /// `count`, keeping the (form, stolen) ordering intact and removing the
    /// stack at zero.
    private func replacing(_ item: FormID, stolen: Bool, with count: Int32) -> Self {
        var result = self
        result.stacks.removeAll { $0.item == item && $0.stolen == stolen }
        guard count > 0 else { return result }
        let stack = InventoryStack(item: item, count: count, stolen: stolen)
        let index = result.stacks.firstIndex {
            $0.item.rawValue > item.rawValue || ($0.item == item && $0.stolen && !stolen)
        }
        result.stacks.insert(stack, at: index ?? result.stacks.endIndex)
        return result
    }
}

nonisolated extension WorldStateComponentKind {
    /// Everything one owner holds, plus its equipped set. The value type is
    /// `ReferenceInventoryState`, which lives in
    /// `Sources/OpenSkyInventoryInterface/InventoryComponent.swift` because it
    /// carries stack arithmetic of its own rather than being a plain field bag.
    public static let inventory = Self(rawValue: "inventory", order: 4)
}
