// The get-up of a raised corpse in a save
// (docs/skyrim/magic/raising-a-corpse.md#a-save-during-the-clip).

public import OpenSkyWorldState

/// A corpse whose get-up clip ran when the game was saved.
nonisolated public struct SavedCorpseRise: WorldStateComponent, Equatable, Sendable {
    /// Seconds since the clip started.
    public var elapsed: Float

    public static var componentKind: WorldStateComponentKind {
        .savedCorpseRise
    }

    public init(elapsed: Float) {
        self.elapsed = elapsed
    }
}

nonisolated extension WorldStateComponentKind {
    public static let savedCorpseRise = Self(
        rawValue: "savedCorpseRise", order: 79, affectsCellBuild: false
    )
}
