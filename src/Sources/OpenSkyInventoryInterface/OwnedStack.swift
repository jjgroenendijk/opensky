// The owner and the condition a container entry or a leveled item entry gives its items
// through `COED`.
// See docs/skyrim/formats/leveled-lists.md#owner-data.

import OpenSkyFormatsESM
import OpenSkyGameData

/// The `COED` of one entry. A condition within 0.0001 of 1 is none.
nonisolated struct EntryData {
    var owner: ItemOwner?
    var condition: Float?

    init(owner: ItemOwner? = nil, condition: Float? = nil) {
        self.owner = owner
        self.condition = condition.flatMap { abs($0 - 1) > 0.0001 ? $0 : nil }
    }
}

/// One stack that plugin data gives, with the owner and the temper level of its entry.
nonisolated public struct OwnedStack: Equatable, Sendable {
    public let stack: InventoryStack
    public let owner: ItemOwner?
    public let level: Int32

    public init(_ stack: InventoryStack, owner: ItemOwner? = nil, level: Int32 = 0) {
        self.stack = stack
        self.owner = owner
        self.level = level
    }
}

nonisolated extension ContainerEntry {
    var itemData: EntryData {
        EntryData(
            owner: owner.map { ItemOwner(form: $0, data: ownerCondition ?? 0) },
            condition: condition
        )
    }
}

nonisolated extension LeveledList.Entry {
    var itemData: EntryData {
        EntryData(
            owner: owner.map { ItemOwner(form: $0, data: ownerCondition ?? 0) },
            condition: condition
        )
    }
}

nonisolated extension ItemCopyState {
    /// The copies of `stacks` that have an owner or a temper level.
    public init(owned stacks: [OwnedStack]) {
        var copies: [UInt32: [ItemCopy]] = [:]
        for owned in stacks where owned.owner != nil || owned.level > 0 {
            var copy = ItemCopy(level: owned.level)
            copy.owner = owned.owner
            copies[owned.stack.item.rawValue, default: []]
                += Array(repeating: copy, count: Int(max(0, owned.stack.count)))
        }
        self.init(copies: copies)
    }
}

nonisolated extension InventoryBaselineResolver {
    /// The copies in the baseline of `holder` that differ from their record: what the `CNTO`
    /// entries of a container or an actor give, rolled as `baseline(of:)` rolls them.
    public func baselineCopies(of holder: InventoryHolder, frozenLevel: Int?) -> ItemCopyState {
        let roll = roll(of: holder, frozenLevel: frozenLevel)
        switch holder.owner {
        case let .container(base):
            return ItemCopyState(
                owned: containerStacks(base, roll: roll ?? leveling.roll(forActor: base))
            )
        case let .actor(base):
            return ItemCopyState(
                owned: carriedStacks(base, templates: roll.map(actors.rolling) ?? actors)
            )
        case .player:
            return ItemCopyState(owned: carriedStacks(Self.playerBase, templates: actors))
        case .generated:
            return ItemCopyState()
        }
    }
}
