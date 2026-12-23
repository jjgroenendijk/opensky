// The owner and the condition a container entry or a leveled item entry gives its items
// through `COED`.
// See docs/skyrim/formats/leveled-lists.md#owner-data.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// The `COED` of one entry. A condition within 0.0001 of 1 is none.
nonisolated struct EntryData {
    var owner: ItemOwner?
    var condition: Float?

    init(owner: ItemOwner? = nil, condition: Float? = nil) {
        self.owner = owner
        self.condition = condition.flatMap { abs($0 - 1) > 0.0001 ? $0 : nil }
    }
}

/// One stack that plugin data gives, with the owner and the temper level of its entry, and
/// the outfit it is a piece of.
nonisolated public struct OwnedStack: Equatable, Sendable {
    public let stack: InventoryStack
    public let owner: ItemOwner?
    public let level: Int32
    public let outfit: FormID?

    public init(
        _ stack: InventoryStack, owner: ItemOwner? = nil, level: Int32 = 0,
        outfit: FormID? = nil
    ) {
        self.outfit = outfit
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
    /// The copies of `stacks` that have an owner, a temper level, or an outfit.
    public init(owned stacks: [OwnedStack]) {
        var copies: [UInt32: [ItemCopy]] = [:]
        for owned in stacks
            where owned.owner != nil || owned.level > 0 || owned.outfit != nil
        {
            var copy = ItemCopy(level: owned.level)
            copy.owner = owned.owner
            copy.outfit = owned.outfit
            copies[owned.stack.item.rawValue, default: []]
                += Array(repeating: copy, count: Int(max(0, owned.stack.count)))
        }
        self.init(copies: copies)
    }
}

nonisolated extension InventoryBaselineResolver {
    /// The copies in the baseline of `holder` that differ from their record: what the `CNTO`
    /// entries of a container or an actor and an actor's outfits give, rolled as `baseline(of:)`
    /// rolls them.
    public func baselineCopies(
        of holder: InventoryHolder,
        frozen: FrozenLeveledRoll?
    ) -> ItemCopyState {
        let roll = roll(of: holder, frozen: frozen)
        switch holder.owner {
        case let .container(base):
            return ItemCopyState(
                owned: containerStacks(base, roll: roll ?? leveling.roll(forActor: base))
            )
        case let .actor(base):
            return actorCopies(base, templates: roll.map(actors.rolling) ?? actors)
        case .player:
            return actorCopies(Self.playerBase, templates: actors)
        case .generated:
            return ItemCopyState()
        }
    }

    /// The marked pieces of both outfits, and what the carried entries give.
    private func actorCopies(_ base: FormID, templates: ActorTemplateResolver) -> ItemCopyState {
        guard let resolved = attempt({ try templates.resolve(base: base) }) else {
            return ItemCopyState()
        }
        let roll = templates.roll(for: base)
        let outfits = [resolved.defaultOutfit.value, resolved.sleepOutfit].compactMap(\.self)
        let pieces = outfits.flatMap { outfit in
            (outfitStacks(outfit, roll: roll) ?? []).map { OwnedStack($0, outfit: outfit) }
        }
        return ItemCopyState(owned: pieces + carriedStacks(base, templates: templates))
    }
}
