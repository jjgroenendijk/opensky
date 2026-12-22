// The owner a container entry or a leveled item entry gives its items through `COED`.
// See docs/skyrim/formats/leveled-lists.md#owner-data.

import OpenSkyFormatsESM
import OpenSkyGameData

/// One stack that plugin data gives, and the owner its entry names.
nonisolated public struct OwnedStack: Equatable, Sendable {
    public let stack: InventoryStack
    public let owner: ItemOwner?

    public init(_ stack: InventoryStack, owner: ItemOwner? = nil) {
        self.stack = stack
        self.owner = owner
    }
}

nonisolated extension ContainerEntry {
    var itemOwner: ItemOwner? {
        owner.map { ItemOwner(form: $0, data: ownerCondition ?? 0) }
    }
}

nonisolated extension LeveledList.Entry {
    var itemOwner: ItemOwner? {
        owner.map { ItemOwner(form: $0, data: ownerCondition ?? 0) }
    }
}

nonisolated extension ItemCopyState {
    /// The copies of `stacks` that have an owner.
    public init(owned stacks: [OwnedStack]) {
        var copies: [UInt32: [ItemCopy]] = [:]
        for owned in stacks where owned.owner != nil {
            var copy = ItemCopy.plain
            copy.owner = owned.owner
            copies[owned.stack.item.rawValue, default: []]
                += Array(repeating: copy, count: Int(max(0, owned.stack.count)))
        }
        self.init(copies: copies)
    }
}

nonisolated extension InventoryBaselineResolver {
    /// The copies in the baseline of `holder` that have an owner: what a container's or an
    /// actor's `CNTO` entries give, leveled entries rolled as `baseline(of:)` rolls them.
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
