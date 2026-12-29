// What a placed actor's or container's leveled lists rolled, and at which player level.
// The cell freezes it when it first loads, and a cell reset rolls again. See
// docs/skyrim/items/leveled-lists.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated public struct LeveledRollState: WorldStateComponent, Hashable, Sendable {
    public var playerLevel: Int
    public var picks: KeptLeveledPicks

    public static var componentKind: WorldStateComponentKind {
        .leveledRoll
    }

    public init(playerLevel: Int, picks: KeptLeveledPicks = KeptLeveledPicks()) {
        self.playerLevel = playerLevel
        self.picks = picks
    }
}

/// The race a script gave a placed actor (`Actor.SetRace`). Its body is built again.
nonisolated public struct ActorRaceState: WorldStateComponent, Hashable, Sendable {
    public var race: FormID
    /// The actor base that has the race, so that each of its actors has it. Nil for a leveled
    /// actor, whose base is its own and ends with its roll.
    public var base: FormID?

    public static var componentKind: WorldStateComponentKind {
        .actorRace
    }

    public init(race: FormID, base: FormID? = nil) {
        self.race = race
        self.base = base
    }
}

nonisolated extension ReferenceStateDelta {
    /// What the reference keeps for its rolls: the frozen level and picks, and a changed race.
    public var frozenLeveledRoll: FrozenLeveledRoll? {
        let roll = component(LeveledRollState.self)
        let race = component(ActorRaceState.self)?.race
        guard roll != nil || race != nil else { return nil }
        return FrozenLeveledRoll(
            playerLevel: roll?.playerLevel, picks: roll?.picks ?? KeptLeveledPicks(), race: race
        )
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
    public static let actorRace = Self(rawValue: "actorRace", order: 60)
}

extension WorldStateStore {
    /// What `key` froze, or nil when its cell has not frozen a roll.
    public func frozenLeveledRoll(of key: ReferenceKey) -> FrozenLeveledRoll? {
        delta(for: key)?.frozenLeveledRoll
    }

    /// The next roll of `key` is a new one. A race that only this leveled actor has goes too.
    @discardableResult
    public func endLeveledRoll(of key: ReferenceKey) -> Bool {
        var changed = reset(.leveledRoll, for: key)
        changed = reset(.temporaryActorBase, for: key) || changed
        if let race = component(ActorRaceState.self, for: key), race.base == nil {
            changed = reset(.actorRace, for: key) || changed
        }
        return changed
    }

    /// The race a script gave each actor base.
    public func changedBaseRaces() -> [FormID: FormID] {
        var races: [FormID: FormID] = [:]
        for key in sortedDirtyKeys() {
            guard let state = component(ActorRaceState.self, for: key), let base = state.base
            else { continue }
            races[base] = state.race
        }
        return races
    }

    /// The roll of the placed actor `key` of `base`, as its cell froze it.
    public func leveledRoll(
        of key: ReferenceKey, base: FormID, with roller: LeveledListRoller
    ) -> LeveledRoll {
        roller.roll(for: key, base: base, cell: nil, frozen: frozenLeveledRoll(of: key))
    }
}
