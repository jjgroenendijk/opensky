// How often an actor's path failed at one spot, and the move along a fallback path that waits.
// The game saves both with the actor. See docs/skyrim/ai/failed-paths.md.

public import OpenSkyGameData

/// A move along the fallback path that waits for its moment.
nonisolated public struct PathFallbackMove: Equatable, Sendable {
    public let point: SIMD3<Float>
    /// The radius of the actor's body.
    public let radius: Float
    /// How long the move has waited.
    public var seconds: Float

    public init(point: SIMD3<Float>, radius: Float, seconds: Float = 0) {
        self.point = point
        self.radius = radius
        self.seconds = seconds
    }
}

nonisolated public struct PathFailureState: WorldStateComponent, Sendable {
    public var count: Int
    /// Where the actor stood at the last failure.
    public var place: SIMD3<Float>
    public var space: SceneSpace?
    public var move: PathFallbackMove?

    public static var componentKind: WorldStateComponentKind {
        .pathFailures
    }

    public init(
        count: Int, place: SIMD3<Float>, space: SceneSpace?, move: PathFallbackMove? = nil
    ) {
        self.count = count
        self.place = place
        self.space = space
        self.move = move
    }
}

nonisolated extension WorldStateComponentKind {
    public static let pathFailures = Self(
        rawValue: "pathFailures", order: 60, affectsCellBuild: false
    )
}
