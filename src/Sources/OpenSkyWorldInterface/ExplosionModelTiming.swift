// When an explosion hits and how long it lives, from its model's animation. See
// docs/skyrim/combat/explosions.md#the-life-of-an-explosion.

/// The times of one explosion model, in seconds after the explosion starts.
nonisolated public struct ExplosionModelTiming: Equatable, Sendable {
    /// An explosion lives at least this long.
    public static let shortestLife: Float = 3

    /// When the explosion does its damage: 0 for a model without a `Hit` key.
    public let hitSeconds: Float
    public let lifeSeconds: Float

    /// `sequenceEnd` is the end time of the model's area effect sequence, or 0 without one.
    public init(hitSeconds: Float = 0, sequenceEnd: Float = 0) {
        self.hitSeconds = hitSeconds.isFinite ? max(0, hitSeconds) : 0
        lifeSeconds = sequenceEnd.isFinite ? max(Self.shortestLife, sequenceEnd) : Self.shortestLife
    }

    /// The light burns out over the first half of the life.
    public var lightSeconds: Float {
        lifeSeconds / 2
    }
}

/// How far the load of an explosion's model is. An explosion starts once it is loaded.
nonisolated public enum ExplosionModelState: Equatable, Sendable {
    case loading
    case loaded(ExplosionModelTiming)
    /// The model cannot load, so the explosion never starts.
    case failed
}
