// The sequence a script plays on a placed mesh, kept over a cell unload and in a save
// (docs/skyrim/scripting/papyrus-world-reads.md#playgamebryoanimation).

public import OpenSkyWorldState

nonisolated public struct SavedObjectSequence: WorldStateComponent, Sendable {
    public let name: String
    /// Seconds since the sequence started.
    public let seconds: Float

    public static var componentKind: WorldStateComponentKind {
        .savedObjectSequence
    }

    public init(name: String, seconds: Float) {
        self.name = name
        self.seconds = seconds
    }
}

nonisolated extension WorldStateComponentKind {
    /// The sequence a script plays on a placed mesh. Keyed by the reference.
    static let savedObjectSequence = Self(
        rawValue: "savedObjectSequence", order: 74, affectsCellBuild: false
    )
}
