// What an actor's values are before anything at runtime touched them. Never
// saved: derived from plugin data, so a reset restores what the records say.
// See docs/skyrim/progression/actor-values.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// Which plugin record an actor's baseline comes from.
///
/// A `ReferenceKey` alone cannot answer this — the store keys state by identity
/// and knows nothing about record types — so the caller holding the placement
/// says which kind of subject it has. The shape mirrors `InventoryOwner`
/// deliberately: the two travel together at every call site that has an ACHR.
nonisolated public enum ActorValueSubject: Hashable, Sendable {
    /// The player. No record in this engine describes the player
    /// (`ReferenceKey.player`), so its baseline comes from the configured
    /// player race rather than from an NPC_.
    case player
    /// A placed ACHR, identified by its NPC_ base record.
    case actor(base: FormID)
    /// An actor with no plugin baseline — a summon a later milestone creates.
    case generated
}

/// One subject's identity, its baseline source, and the cell its mutations are
/// attributed to.
///
/// The three travel together for the same reason `InventoryHolder`'s do: every
/// mutation needs all three, and passing them separately is how a mutation ends
/// up attributed to the wrong cell.
nonisolated public struct ActorValueHolder: Hashable, Sendable {
    public let key: ReferenceKey
    public let subject: ActorValueSubject
    public let cell: CellSceneLocation?

    public init(key: ReferenceKey, subject: ActorValueSubject, cell: CellSceneLocation? = nil) {
        self.key = key
        self.subject = subject
        self.cell = cell
    }

    /// The player, who belongs to no cell.
    public static let player = ActorValueHolder(key: .player, subject: .player, cell: nil)
}

/// One subject's maximums and regeneration rates.
nonisolated public struct ActorValueBaseline: Equatable, Sendable {
    public let maximums: ActorValues
    /// Percent of each maximum restored per second, from RACE DATA.
    /// The base of `HealRate`, `MagickaRate` and `StaminaRate`.
    public let regenPercentPerSecond: ActorValues
    /// Base values for the non-primary actor values the subject's records author,
    /// by vanilla table index. Sparse: an absent index reads
    /// `ActorValueIdentity.defaultValue(at:)`.
    public let general: [Int32: Float]
    /// The level the derivation used: the ACBS level or its `PC Level Mult` scaling
    /// for an NPC, and the character level for the player. `GetLevel` reports it.
    public let level: Int
    /// The race's `DATA` child flag, which `IsChild` reports.
    public let isChild: Bool
    /// The race the derivation used, which `GetIsRace` reports.
    public let race: FormID?
    /// The traits-resolved `ACBS` female flag, which `GetIsSex` reports. Nil when unknown.
    public let isFemale: Bool?
    /// The NPC_ record's own `ACBS` flags, not followed through a template. Empty for
    /// the player and for a subject with no record.
    public var recordFlags: ActorBase.Flags = []
    /// The race's `KWDA` keywords, which `IsUndead` tests.
    public var raceKeywords: [FormID] = []
    /// The `NPC_` `KWDA` keywords, from its template when the Keywords flag (0x1000) is set.
    public var actorKeywords: [FormID] = []
    /// The race's injured health share, 0 to 1: below it `GetIsInjured` is 1.
    public var injuredHealthPercent: Float = 0
    /// The race skips `CombatHealthRegenMult` (docs/skyrim/progression/actor-value-store.md).
    public var regeneratesHealthInCombat = false
    /// Whether the actor may draw a weapon while it swims. True without a race.
    public var drawsInWater = true
    /// The race's unarmed reach in world units, before scale. Nil without a race.
    public var unarmedReach: Float?
    /// `NPC_` `NAM8`: the noise of an attack no weapon gives one. A value above 4 is 1.
    public var soundLevel: UInt32 = 1
    /// The 2D radius of the actor record's own `OBND`: the room it needs when summoned.
    public var footprintRadius: Float = 0

    public init(
        maximums: ActorValues,
        regenPercentPerSecond: ActorValues,
        general: [Int32: Float] = [:],
        level: Int = PlayerLevelSource.startingLevel,
        isChild: Bool = false,
        race: FormID? = nil,
        isFemale: Bool? = nil
    ) {
        self.maximums = maximums
        self.regenPercentPerSecond = regenPercentPerSecond
        self.general = general
        self.level = max(PlayerLevelSource.startingLevel, level)
        self.isChild = isChild
        self.race = race
        self.isFemale = isFemale
    }

    /// The base value `index` starts from: what the records author, or the vanilla
    /// default. Nil for an index outside the table. A primary answers its re-derived
    /// maximum, which its base override is an offset from.
    public func base(at index: Int32) -> Float? {
        if let kind = ActorValueIdentity.kind(at: index) {
            return maximums[kind]
        }
        if let rate = regenerationRate(at: index) {
            return rate
        }
        guard let fallback = ActorValueIdentity.defaultValue(at: index) else { return nil }
        return general[index] ?? fallback
    }

    /// Every actor value's derived base keyed by vanilla index, primaries
    /// included — the shape a snapshot carries so a condition and a Papyrus
    /// native can resolve an override without reaching the runtime.
    public var basesByIndex: [Int32: Float] {
        var values = general
        for kind in ActorValueKind.allCases {
            values[ActorValueIdentity.index(of: kind)] = maximums[kind]
            values[ActorValueIdentity.rateIndex(of: kind)] = regenPercentPerSecond[kind]
        }
        return values
    }

    private func regenerationRate(at index: Int32) -> Float? {
        ActorValueKind.allCases.first { ActorValueIdentity.rateIndex(of: $0) == index }
            .map { regenPercentPerSecond[$0] }
    }

    /// The same baseline reported at a different level, which is what the
    /// player's fallback needs: the numbers come from nowhere, but the level is
    /// the character's own and is known even before chargen picks a race.
    public func atLevel(_ level: Int) -> ActorValueBaseline {
        ActorValueBaseline(
            maximums: maximums,
            regenPercentPerSecond: regenPercentPerSecond,
            general: general,
            level: level
        )
    }
}

/// Re-derives actor-value baselines from plugin data.
///
/// Immutable and buildable once per load order, matching the `*Resolver`
/// convention: nothing here mutates after `init`, so it is freely readable from
/// the cell-build queue.
nonisolated public struct ActorValueBaselineResolver: Sendable {
    /// Every playable vanilla race authors the same level-1 attributes, so the
    /// player's baseline is that triple until character generation exists to
    /// pick a race. Probed rather than remembered — see
    /// docs/skyrim/progression/actor-value-store.md for the records this number came from.
    public static let vanillaPlayerStartingValues = ActorValues(repeating: 100)

    /// The non-primary baselines a subject with no records behind it reads: the
    /// documented skill floor and the Creation Kit's default speed multiplier,
    /// and nothing else. A summon has no race to carry a mass or a carry
    /// weight, so both stay at the table default rather than borrowing a
    /// number from an actor it is not.
    public static let recordlessGeneralValues = ActorValueDerivation
        .generalBaseValues(inputs: ActorValueInputs())

    /// Record-side derivation. Optional so a synthetic scene, a benchmark and a
    /// unit test can drive the runtime without loading a plugin: with no
    /// resolver every actor baseline is `fallback`.
    public let resolver: ActorValueResolver?
    /// Race whose starting attributes the player uses when the race menu chose none.
    /// Nil reads the `Player` record's race.
    public let playerRace: FormID?
    /// Baseline handed to a subject nothing can be derived for: the player
    /// before chargen, a summon, an NPC_ whose chain will not walk.
    public let fallback: ActorValueBaseline
    /// Where the player's own level is published. The same reference the resolver
    /// reads for `PC Level Mult` scaling, so the two cannot disagree.
    public let playerLevel: PlayerLevelSource
    /// The resolver's roller; without a resolver, one over `playerLevel`.
    public let leveling: LeveledListRoller
    /// The vanilla `Player` NPC_ record.
    static let playerRecord = FormID(0x7)

    public init(
        resolver: ActorValueResolver? = nil,
        playerRace: FormID? = nil,
        fallback: ActorValueBaseline = ActorValueBaseline(
            maximums: ActorValueBaselineResolver.vanillaPlayerStartingValues,
            regenPercentPerSecond: .zero,
            general: ActorValueBaselineResolver.recordlessGeneralValues
        ),
        playerLevel: PlayerLevelSource? = nil
    ) {
        self.resolver = resolver
        self.playerRace = playerRace
        self.fallback = fallback
        let level = playerLevel ?? resolver?.playerLevelSource ?? PlayerLevelSource()
        self.playerLevel = level
        leveling = resolver?.templates.leveling ?? LeveledListRoller(playerLevel: level)
    }

    /// The baseline for one subject, rolled by a placed actor's `roll` or else by its
    /// base. A broken template chain degrades to `fallback`;
    /// `ActorValueResolver.resolve(base:)` reports the failure.
    public func baseline(
        for subject: ActorValueSubject, roll: LeveledRoll? = nil
    ) -> ActorValueBaseline {
        switch subject {
        case .player:
            playerBaseline(race: nil)
        case let .actor(base):
            actorBaseline(base: base, resolver: resolver?.rolling(roll))
        case .generated:
            fallback
        }
    }

    /// The race the player's baseline derives from: `chosen` (the race menu's), else the
    /// configured race, else the `Player` record's race.
    public func playerRace(chosen: FormID?) -> FormID? {
        chosen.flatMap { $0.rawValue == 0 ? nil : $0 } ?? playerRace ?? resolver?.templates
            .actors[Self.playerRecord.rawValue]?.race
    }

    /// The player's baseline for the race `chosen` in the race menu. The race's `DATA`
    /// skill bonuses add to the skill floor, so a Nord starts with One-Handed 20.
    public func playerBaseline(race chosen: FormID?) -> ActorValueBaseline {
        let raceID = playerRace(chosen: chosen)
        guard
            let resolver,
            let race = raceID.flatMap({ resolver.races[$0.rawValue] })
        else {
            return fallback.atLevel(playerLevel.level)
        }
        // The `Player` record's ACBS offsets add to the race's values: +50 each in
        // vanilla, so a vanilla race's 50 becomes the 100 the game starts with.
        let offsets = resolver.templates.actors[Self.playerRecord.rawValue]?.stats
        var baseline = ActorValueBaseline(
            maximums: ActorValues(
                health: max(0, race.stats.startingHealth + Float(offsets?.healthOffset ?? 0)),
                magicka: max(0, race.stats.startingMagicka + Float(offsets?.magickaOffset ?? 0)),
                stamina: max(0, race.stats.startingStamina + Float(offsets?.staminaOffset ?? 0))
            ),
            regenPercentPerSecond: ActorValues(
                health: race.stats.healthRegenPercent,
                magicka: race.stats.magickaRegenPercent,
                stamina: race.stats.staminaRegenPercent
            ),
            // The player has no NPC_ in this engine, so the non-primary
            // baselines come from the race alone: no ACBS speed multiplier and
            // no class spread, which is exactly the level-1 unclassed actor the
            // player is before chargen exists.
            general: ActorValueDerivation.generalBaseValues(
                inputs: ActorValueInputs(race: race.stats),
                settings: resolver.settings
            ),
            // The player's level is the character level, not a derived one:
            // nothing in the records describes the player, and the number a
            // `PC Level Mult` actor scales against has to be the same number
            // `GetLevel` reports for them.
            level: playerLevel.level,
            isChild: race.flags.contains(.child),
            race: raceID
        )
        baseline.raceKeywords = race.details.keywords
        baseline.unarmedReach = race.details.properties?.unarmedReach
        baseline.drawsInWater = race.flags.drawsInWater
        let record = resolver.templates.actors[Self.playerRecord.rawValue]
        baseline.actorKeywords = record?.details.keywords ?? []
        baseline.soundLevel = Self.soundLevel(record?.details.soundLevel)
        baseline.footprintRadius = record?.details.bounds?.radius2D ?? 0
        return baseline
    }

    private func actorBaseline(base: FormID, resolver: ActorValueResolver?) -> ActorValueBaseline {
        guard
            let resolver,
            let resolved = attempt({ try resolver.resolve(base: base) })
        else {
            return fallback
        }
        let actor = attempt { try resolver.templates.resolve(base: base) }
        // The AI attributes follow the template's Use AI Data flag, as the record does.
        let aiData = attempt { try resolver.templates.resolveFactions(base: base) }?.aiData.value
        let general = resolved.generalBaseValues
            .merging((aiData ?? .absent).actorValues) { _, authored in authored }
        var baseline = ActorValueBaseline(
            maximums: resolved.maximums,
            regenPercentPerSecond: Self.regeneration(
                resolved, flags: resolver.templates.actors[base.rawValue]?.flags ?? [],
                race: resolved.race.flatMap { resolver.races[$0.rawValue] }
            ),
            general: general,
            level: resolved.level,
            isChild: resolved.race
                .flatMap { resolver.races[$0.rawValue]?.flags.contains(.child) } ?? false,
            race: resolved.race,
            isFemale: actor?.isFemale.value
        )
        baseline.recordFlags = resolver.templates.actors[base.rawValue]?.flags ?? []
        let race = resolved.race.flatMap { resolver.races[$0.rawValue] }
        baseline.raceKeywords = race?.details.keywords ?? []
        baseline.actorKeywords = Self.keywords(base: base, resolver: resolver)
        baseline.injuredHealthPercent = race?.details.properties?.injuredHealthPercent ?? 0
        baseline.regeneratesHealthInCombat = race?.flags
            .contains(.regeneratesHealthInCombat) ?? false
        baseline.unarmedReach = race?.details.properties?.unarmedReach
        baseline.drawsInWater = race?.flags.drawsInWater ?? true
        // The sound level is a Traits field: it comes from the record the race came from.
        let traits = actor.map(\.race.source) ?? base
        baseline.soundLevel = Self.soundLevel(
            resolver.templates.actors[traits.rawValue]?.details.soundLevel
        )
        // OBND belongs to the record itself, never to a template.
        baseline.footprintRadius = resolver.templates.actors[base.rawValue]?.details.bounds?
            .radius2D ?? 0
        return baseline
    }

    /// An NPC of a playable race regains no health by itself, unless it is essential or
    /// protected.
    private static func regeneration(
        _ resolved: ResolvedActorValues, flags: ActorBase.Flags, race: Race?
    ) -> ActorValues {
        var percents = resolved.regenPercentPerSecond
        if race?.flags.contains(.playable) == true, flags.isDisjoint(with: [
            .essential,
            .protected
        ]) {
            percents.health = 0
        }
        return percents
    }

    /// The keywords of the first record in the template chain that does not pass the
    /// Keywords flag on to its template.
    static func keywords(base: FormID, resolver: ActorValueResolver) -> [FormID] {
        guard let (npcs, _) = attempt({ try resolver.templates.resolveChain(base: base) })
        else { return resolver.templates.actors[base.rawValue]?.details.keywords ?? [] }
        var index = 0
        while
            index < npcs.count - 1, npcs[index].template != nil,
            npcs[index].templateFlags.contains(.useKeywords)
        {
            index += 1
        }
        return npcs.indices.contains(index) ? npcs[index].details.keywords : []
    }

    static func soundLevel(_ raw: UInt32?) -> UInt32 {
        guard let raw, raw <= 4 else { return 1 }
        return raw
    }
}
