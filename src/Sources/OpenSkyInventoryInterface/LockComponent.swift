// Lock state of one door or container: the XLOC baseline with a runtime delta on
// top. The difficulty bands and their names are on docs/skyrim/world/locks.md.

public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// A runtime override of a reference's lock: Papyrus `Lock`, a key, or a picked lock.
nonisolated public struct ReferenceLockState: WorldStateComponent, Hashable, Sendable {
    public var isLocked: Bool
    /// The XLOC level byte, 255 for "requires key".
    public var level: UInt8
    public var key: FormID?

    public static var componentKind: WorldStateComponentKind {
        .lock
    }

    public init(isLocked: Bool, level: UInt8, key: FormID?) {
        self.isLocked = isLocked
        self.level = level
        self.key = key
    }

    /// The plugin baseline, or nil when the reference has no XLOC.
    public init?(baseline lock: LockData?) {
        guard let lock else { return nil }
        self.init(isLocked: true, level: lock.level.rawValue, key: lock.key)
    }

    var difficulty: LockDifficulty {
        LockDifficulty(level: level)
    }

    public func difficulty(noviceMaximum: UInt8) -> LockDifficulty {
        LockDifficulty(level: level, noviceMaximum: noviceMaximum)
    }

    /// `delta` over `baseline`. Nil when neither exists: the reference has no lock.
    public static func resolve(
        baseline: LockData?,
        delta: ReferenceLockState?
    ) -> ReferenceLockState? {
        delta ?? ReferenceLockState(baseline: baseline)
    }
}

/// The level a leveled lock shows (docs/skyrim/world/locks.md#leveled-locks).
nonisolated public enum LeveledLockRule {
    public static let maximumLevel = 99

    /// The authored level plus the encounter level times the whole part of
    /// `fLeveledLockMult`, at most 99. A lock that needs a key keeps 255.
    public static func level(
        authored: UInt8, encounterLevel: Int, multiplier: Float = 1.5
    ) -> UInt8 {
        guard LockDifficulty(level: authored).isPickable, multiplier.isFinite else {
            return authored
        }
        let step = Int(multiplier.rounded(.towardZero))
        return UInt8(clamping: min(Int(authored) + max(0, encounterLevel) * step, maximumLevel))
    }

    /// Whether `state` still has the level its `XLOC` scales.
    public static func scales(_ state: ReferenceLockState, baseline: LockData?) -> Bool {
        baseline?.isLeveled == true && baseline?.level.rawValue == state.level
    }

    /// The level `state` shows, also the one `GetLockLevel` answers.
    public static func shownLevel(
        of state: ReferenceLockState, baseline: LockData?, encounterLevel: () -> Int
    ) -> UInt8 {
        guard scales(state, baseline: baseline) else { return state.level }
        return level(authored: state.level, encounterLevel: encounterLevel())
    }
}

nonisolated extension WorldStateComponentKind {
    /// Lock state, apart from activation bookkeeping, so a relock leaves counts alone.
    public static let lock = Self(rawValue: "lock", order: 21)
}
