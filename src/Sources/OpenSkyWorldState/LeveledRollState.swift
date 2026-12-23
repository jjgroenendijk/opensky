// What a placed actor's or container's leveled lists rolled, and at which player level.
// The cell freezes it when it first loads, and a cell reset rolls again. See
// docs/skyrim/items/leveled-lists.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated public struct LeveledRollState: WorldStateComponent, Hashable, Sendable {
    public var frozen: FrozenLeveledRoll

    public var playerLevel: Int {
        frozen.playerLevel
    }

    public static var componentKind: WorldStateComponentKind {
        .leveledRoll
    }

    public init(playerLevel: Int, picks: KeptLeveledPicks = KeptLeveledPicks()) {
        frozen = FrozenLeveledRoll(playerLevel: playerLevel, picks: picks)
    }
}

nonisolated extension WorldStateComponentKind {
    /// The build already rolled at the level the freeze writes, so the write
    /// rebuilds nothing.
    public static let leveledRoll = Self(
        rawValue: "leveledRoll",
        order: 44,
        affectsCellBuild: false
    )
}

extension WorldStateStore {
    /// What `key` froze, or nil when its cell has not frozen a roll.
    public func frozenLeveledRoll(of key: ReferenceKey) -> FrozenLeveledRoll? {
        component(LeveledRollState.self, for: key)?.frozen
    }

    /// The roll of the placed actor `key` of `base`, as its cell froze it.
    public func leveledRoll(
        of key: ReferenceKey, base: FormID, with roller: LeveledListRoller
    ) -> LeveledRoll {
        roller.roll(for: key, base: base, cell: nil, frozen: frozenLeveledRoll(of: key))
    }
}
