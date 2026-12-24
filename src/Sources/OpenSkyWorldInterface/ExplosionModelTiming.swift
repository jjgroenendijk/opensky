// When an explosion hits and how long it lives, from its model's animation. See
// docs/skyrim/combat/explosions.md#the-life-of-an-explosion.

public import OpenSkyFormatsCore
public import simd

/// A blast node of an object's model, where a destruction stage sets an explosion off.
nonisolated public struct ExplosionMarker: Equatable, Sendable {
    let minimumStage: Int
    let maximumStage: Int
    /// The node's place in the model.
    public let transform: float4x4

    public init(minimumStage: Int, maximumStage: Int, transform: float4x4) {
        self.minimumStage = minimumStage
        self.maximumStage = maximumStage
        self.transform = transform
    }

    /// Whether the node is active at this model damage stage; both limits count.
    public func isActive(atStage stage: Int) -> Bool {
        minimumStage <= stage && stage <= maximumStage
    }
}

/// The times of one explosion model, in seconds after the explosion starts.
nonisolated public struct ExplosionModelTiming: Equatable, Sendable {
    /// An explosion lives at least this long.
    public static let shortestLife: Float = 3

    /// When the explosion does its damage: 0 for a model without a `Hit` key.
    public let hitSeconds: Float
    public let lifeSeconds: Float
    /// The blast nodes of the model, for an object that a destruction stage blows up.
    public var markers: [ExplosionMarker] = []
    /// The sphere around the model, for an object without an active blast node.
    public var bound: BoundingSphere?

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
