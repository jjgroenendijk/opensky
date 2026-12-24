// The actor to blame for what a reference does, from `SetActorCause` or an explosion. See
// docs/skyrim/scripting/papyrus-world-reads.md#setactorcause.

public import OpenSkyFormatsESM

nonisolated public struct ReferenceActorCause: WorldStateComponent, Hashable, Sendable {
    public let actor: ReferenceKey
    /// Where the actor stood when it became the cause.
    public let position: SIMD3<Float>

    public static var componentKind: WorldStateComponentKind {
        .actorCause
    }

    public init(actor: ReferenceKey, position: SIMD3<Float>) {
        self.actor = actor
        self.position = position
    }
}

nonisolated extension WorldStateComponentKind {
    public static let actorCause = Self(
        rawValue: "actorCause", order: 70, affectsCellBuild: false
    )
}
