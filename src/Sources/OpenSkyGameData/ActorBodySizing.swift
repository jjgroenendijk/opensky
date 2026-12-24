// The game's rule for how an actor's collision shape follows its scale.
// See docs/skyrim/physics/character-shapes.md#size-and-scale.

/// Which parts of an actor's shape grow with its full scale.
nonisolated public enum ActorBodySizing: Equatable, Sendable {
    /// An actor with the keyword `ActorTypeNPC`: nothing grows.
    case person
    /// A person of a child race: only the height grows.
    case child
    /// An actor without the keyword: the shape and the step height grow.
    case creature

    public init(isPerson: Bool, isChildRace: Bool) {
        self = isPerson ? (isChildRace ? .child : .person) : .creature
    }

    public func halfExtents(_ bound: SIMD3<Float>, scale: Float) -> SIMD3<Float> {
        switch self {
        case .person: bound
        case .child: bound * SIMD3(1, 1, scale)
        case .creature: bound * scale
        }
    }

    public func stepScale(_ scale: Float) -> Float {
        self == .creature ? scale : 1
    }
}
