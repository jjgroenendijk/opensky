// What a leveled roll reads besides the list: the player level, the settings,
// the `LVLG` chance-none globals, and the encounter zone and difficulty each
// placed reference was built with. Every resolver of one session shares one
// roller, and one owner's `LeveledRoll` gives each of them the same pick.
// See docs/skyrim/items/leveled-lists.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import Synchronization

/// Where a leveled actor base was placed: the zone of its cell and its `XLCM`.
nonisolated public struct LeveledActorPlacement: Equatable, Sendable {
    public var zone: EncounterZone?
    public var difficulty: LeveledActorDifficulty

    public init(zone: EncounterZone?, difficulty: LeveledActorDifficulty) {
        self.zone = zone
        self.difficulty = difficulty
    }
}

/// The placements cell builds record. Locked, because the build queue writes them
/// and main-actor resolvers read them.
nonisolated public final class LeveledPlacements: Sendable {
    private struct State {
        var actors: [UInt32: LeveledActorPlacement] = [:]
        var references: [ReferenceKey: LeveledActorPlacement] = [:]
        var cells: [CellSceneLocation: EncounterZone] = [:]
        var locks: [ReferenceKey: EncounterZone] = [:]
    }

    private let state = Mutex(State())

    public init() {}

    /// The newest build of a base wins, as the game rolls again when a cell loads.
    public func record(actor base: FormID, _ placement: LeveledActorPlacement) {
        state.withLock { $0.actors[base.rawValue] = placement }
    }

    public func record(reference: ReferenceKey, _ placement: LeveledActorPlacement) {
        state.withLock { $0.references[reference] = placement }
    }

    public func record(cell: CellSceneLocation, zone: EncounterZone?) {
        state.withLock { $0.cells[cell] = zone }
    }

    /// A locked reference's own zone, which its leveled lock reads before the cell's.
    public func record(lock: ReferenceKey, zone: EncounterZone) {
        state.withLock { $0.locks[lock] = zone }
    }

    func zone(ofLock lock: ReferenceKey) -> EncounterZone? {
        state.withLock { $0.locks[lock] }
    }

    public func placement(of base: FormID) -> LeveledActorPlacement? {
        state.withLock { $0.actors[base.rawValue] }
    }

    public func placement(ofReference reference: ReferenceKey) -> LeveledActorPlacement? {
        state.withLock { $0.references[reference] }
    }

    public func zone(of cell: CellSceneLocation) -> EncounterZone? {
        state.withLock { $0.cells[cell] }
    }
}

/// The seed and levels one owner's rolls read. Every resolver that gets the same
/// roll picks the same entries, and a memo keyed on it derives again when it changes.
nonisolated public struct LeveledRoll: Hashable, Sendable {
    public let seed: UInt64
    public let playerLevel: Int
    public let encounterLevel: Int
    public let difficulty: LeveledActorDifficulty
    /// The `LeveledScriptEdits` revision the roll saw.
    let revision: Int
    /// What the owner's lists gave when its cell froze them. They answer before a new roll.
    let kept: KeptLeveledPicks
    /// The race a script gave the owner, in place of its record's.
    public internal(set) var race: FormID?

    init(
        seed: UInt64, playerLevel: Int, encounterLevel: Int,
        difficulty: LeveledActorDifficulty = .none, revision: Int = 0,
        kept: KeptLeveledPicks = KeptLeveledPicks()
    ) {
        self.seed = seed
        self.playerLevel = playerLevel
        self.encounterLevel = encounterLevel
        self.difficulty = difficulty
        self.revision = revision
        self.kept = kept
    }

    /// The same levels with another draw, for a list that rolls again during play. `draw` is
    /// a number that differs at each roll, such as the next journal sequence. Nothing is kept.
    public func redrawn(at draw: UInt64) -> LeveledRoll {
        var roll = LeveledRoll(
            seed: seed ^ (draw &* 0x9E37_79B9_7F4A_7C15), playerLevel: playerLevel,
            encounterLevel: encounterLevel, difficulty: difficulty, revision: revision
        )
        roll.race = race
        return roll
    }

    /// The same roll with the race of the owner's record.
    public var withFirstRace: LeveledRoll {
        var roll = self
        roll.race = nil
        return roll
    }

    /// What an item or spell list asks at.
    public var request: LeveledRequest {
        LeveledRequest(level: encounterLevel, playerLevel: playerLevel)
    }
}

/// An actor base and the roll it resolved with, the key of a derived-baseline memo.
nonisolated public struct LeveledActorRollKey: Hashable, Sendable {
    public let base: FormID
    public let roll: LeveledRoll

    public init(base: FormID, roll: LeveledRoll) {
        self.base = base
        self.roll = roll
    }
}

nonisolated public struct LeveledListRoller: Sendable {
    public let playerLevel: PlayerLevelSource
    public let settings: LeveledListSettings
    public let placements: LeveledPlacements
    public let scriptEdits: LeveledScriptEdits
    private let chanceNoneGlobal: @Sendable (FormID) -> Float?

    public init(
        playerLevel: PlayerLevelSource = PlayerLevelSource(),
        settings: LeveledListSettings = .fallback,
        placements: LeveledPlacements = LeveledPlacements(),
        scriptEdits: LeveledScriptEdits = LeveledScriptEdits(),
        chanceNoneGlobal: @escaping @Sendable (FormID) -> Float? = { _ in nil }
    ) {
        self.playerLevel = playerLevel
        self.settings = settings
        self.placements = placements
        self.scriptEdits = scriptEdits
        self.chanceNoneGlobal = chanceNoneGlobal
    }

    /// The roll of an actor base with no placed reference in hand, seeded by the base.
    public func roll(forActor base: FormID) -> LeveledRoll {
        var roll = roll(
            seed: UInt64(base.rawValue), placement: placements.placement(of: base),
            playerLevel: playerLevel.level
        )
        roll.race = scriptEdits.race(ofBase: base)
        return roll
    }

    /// The roll of one placed actor or container, seeded by its key. `frozen` is
    /// what its cell froze; nil rolls at the live level.
    public func roll(
        for reference: ReferenceKey, base: FormID?, cell: CellSceneLocation?,
        frozen: FrozenLeveledRoll?
    ) -> LeveledRoll {
        let placement = placements.placement(ofReference: reference)
            ?? base.flatMap(placements.placement(of:))
            ?? LeveledActorPlacement(zone: cell.flatMap(placements.zone(of:)), difficulty: .none)
        var roll = roll(
            seed: LeveledListRoll.seed(text: reference.description), placement: placement,
            playerLevel: frozen?.playerLevel ?? playerLevel.level,
            kept: frozen?.picks ?? KeptLeveledPicks()
        )
        roll.race = frozen?.race ?? base.flatMap(scriptEdits.race(ofBase:))
        return roll
    }

    /// `CalculateEncounterLevel`: the encounter level of the reference's place times the
    /// difficulty's multiplier, rounded down, and at least 1. A difficulty outside 0
    /// to 3 multiplies by 1 (docs/skyrim/items/leveled-lists.md#encounter-level-for-scripts).
    public func encounterLevel(
        of reference: ReferenceKey, cell: CellSceneLocation?, difficulty: Int32
    ) -> Int32 {
        let level = roll(for: reference, base: nil, cell: cell, frozen: nil).encounterLevel
        let mult = settings.actorMult(LeveledActorDifficulty(rawValue: difficulty) ?? .none)
        return Int32(max(1, (Double(level) * mult).rounded(.down)))
    }

    /// The level a leveled lock adds: that of the reference's own zone, else of its cell's.
    /// Without a zone it is the player's level (docs/skyrim/world/locks.md#leveled-locks).
    public func lockLevel(of reference: ReferenceKey, cell: CellSceneLocation?) -> Int {
        lockLevel(in: placements.zone(ofLock: reference) ?? cell.flatMap(placements.zone(of:)))
    }

    /// The level a leveled lock in `zone` adds, for a lock whose cell no build recorded.
    public func lockLevel(in zone: EncounterZone?) -> Int {
        EncounterLevel.level(playerLevel: playerLevel.level, zone: zone, settings: settings)
    }

    /// A placed actor's roll. Nil for the player and a generated actor.
    public func roll(of holder: ActorValueHolder, frozen: FrozenLeveledRoll?) -> LeveledRoll? {
        guard case let .actor(base) = holder.subject else { return nil }
        return roll(for: holder.key, base: base, cell: holder.cell, frozen: frozen)
    }

    private func roll(
        seed: UInt64, placement: LeveledActorPlacement?, playerLevel: Int,
        kept: KeptLeveledPicks = KeptLeveledPicks()
    ) -> LeveledRoll {
        LeveledRoll(
            seed: seed,
            playerLevel: playerLevel,
            encounterLevel: EncounterLevel.level(
                playerLevel: playerLevel, zone: placement?.zone, settings: settings
            ),
            difficulty: placement?.difficulty ?? .none,
            revision: scriptEdits.revision,
            kept: kept
        )
    }

    /// A request at an exact level, such as a harvested plant's player level.
    public func request(atLevel level: Int) -> LeveledRequest {
        LeveledRequest(level: max(1, level), playerLevel: playerLevel.level)
    }

    /// `LVLG` when it names a global with a value, else `LVLD`. A script's value of
    /// the global wins over the plugin's.
    public func chanceNone(of list: LeveledList) -> Float {
        guard let global = list.chanceNoneGlobal else { return Float(list.chanceNone) }
        return scriptEdits.global(global) ?? chanceNoneGlobal(global) ?? Float(list.chanceNone)
    }

    /// `count` asked of `list` by the owner `seed` names.
    public func roll(
        _ list: LeveledList, count: Int32, request: LeveledRequest, seed: UInt64
    ) -> [LeveledPick] {
        var random = SplitMix64(seed: LeveledListRoll.seed(seed, UInt64(list.formID.rawValue)))
        return LeveledListRoll.roll(
            scriptEdits.edited(list), asked: (count, request),
            chanceNone: chanceNone(of: list),
            settings: settings.specialLoot, random: &random
        )
    }

    /// `count` asked of `list` by the owner of `roll`: what it kept, else a new roll.
    public func roll(_ list: LeveledList, count: Int32, by roll: LeveledRoll) -> [LeveledPick] {
        roll.kept.answer(of: list.formID, count: count)
            ?? self.roll(list, count: count, request: roll.request, seed: roll.seed)
    }

    /// The `LVLN` entry an actor walk takes for the owner of `roll`: the kept one, else a
    /// new roll.
    func actorEntry(_ list: LeveledList, roll: LeveledRoll) -> LeveledList.Entry? {
        if let kept = roll.kept.answer(of: list.formID, count: 1)?.first {
            return kept.entry
        }
        var random = SplitMix64(seed: LeveledListRoll.seed(roll.seed, UInt64(list.formID.rawValue)))
        return LeveledListRoll.actorEntry(
            scriptEdits.edited(list),
            encounterLevel: roll.encounterLevel,
            difficulty: roll.difficulty,
            settings: settings,
            random: &random
        )
    }
}
