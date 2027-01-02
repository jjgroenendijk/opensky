// The rest of the dying timer of an actor in a save
// (docs/skyrim/scripting/papyrus-actor-natives.md).

public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// An actor that died less than the dying time ago, so its `OnDeath` still waits.
nonisolated public struct SavedDyingTime: WorldStateComponent, Equatable, Sendable {
    public var secondsLeft: Float
    public var killer: ReferenceKey?

    public static var componentKind: WorldStateComponentKind {
        .savedDyingTime
    }

    public init(secondsLeft: Float, killer: ReferenceKey?) {
        self.secondsLeft = secondsLeft
        self.killer = killer
    }
}

nonisolated extension WorldStateComponentKind {
    public static let savedDyingTime = Self(
        rawValue: "savedDyingTime", order: 76, affectsCellBuild: false
    )
}
