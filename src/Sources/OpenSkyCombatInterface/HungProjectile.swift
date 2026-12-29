// The model of a projectile that hangs on what it hit: only a picture, with no reference.
// See docs/skyrim/combat/projectiles.md#an-arrow-in-an-actor.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import simd

/// The node an arrow struck, where it was at the hit.
nonisolated public struct StruckNode: Equatable, Sendable {
    public let name: String
    public let toWorld: float4x4

    public init(name: String, toWorld: float4x4) {
        self.name = name
        self.toWorld = toWorld
    }
}

nonisolated public struct HungProjectile: Equatable, Sendable {
    nonisolated public enum Place: Equatable, Sendable {
        /// On a node of an actor, at `local` from it.
        case node(String, of: ReferenceKey, local: float4x4)
        /// In an object or the land.
        case world(float4x4, in: CellSceneLocation)
    }

    public let id: Int
    public let place: Place
    /// The model it flew with.
    public let model: String
    /// When it was hung, on the clock of the runtime.
    public let hungAt: Float
    /// Seconds it has hung in an actor that is awake.
    public var age: Float = 0
    /// How far it has faded out, 0 to 1. Nil until its time is over.
    public private(set) var fade: Float?

    static let fadeSeconds: Float = 2
    /// The most that one update takes off.
    static let largestFadeStep: Float = 0.1

    public init(id: Int, place: Place, model: String, hungAt: Float = 0) {
        self.id = id
        self.place = place
        self.model = model
        self.hungAt = hungAt
    }

    public var isFaded: Bool {
        fade.map { $0 >= 1 } ?? false
    }

    public mutating func startFade() {
        fade = fade ?? 0
    }

    public mutating func advanceFade(by seconds: Float) {
        fade = fade.map { min($0 + min(seconds / Self.fadeSeconds, Self.largestFadeStep), 1) }
    }

    public var actor: ReferenceKey? {
        guard case let .node(_, actor, _) = place else { return nil }
        return actor
    }

    /// Where the model is drawn, with the nodes of its actor in the world. Nil while the
    /// actor has no such node.
    public func transform(nodes: [String: float4x4]) -> float4x4? {
        switch place {
        case let .node(name, _, local): nodes[name].map { $0 * local }
        case let .world(transform, _): transform
        }
    }
}

/// What an actor does with the projectiles that hang on it.
nonisolated public enum ProjectileHost: Equatable, Sendable {
    /// They age and come out.
    case awake
    /// Dead: they stay.
    case still
    /// A child, on which nothing hangs.
    case holdsNone
    /// Not loaded.
    case gone
}
