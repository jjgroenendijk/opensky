// The way a spell takes through the world, which sets off each rune it touches
// (docs/skyrim/magic/runes.md#who-sets-it-off).

nonisolated public struct RuneTouch: Equatable, Sendable {
    public let from: SIMD3<Float>
    public let to: SIMD3<Float>
    /// The radius of the cone or the projectile; 0 for a ray.
    public let radius: Float

    public init(from: SIMD3<Float>, to: SIMD3<Float>, radius: Float = 0) {
        self.from = from
        self.to = to
        self.radius = radius
    }

    /// Whether the way meets a ball of `other` units at `centre`.
    public func meets(_ centre: SIMD3<Float>, radius other: Float) -> Bool {
        let way = to - from
        let length = (way * way).sum()
        let share = length > 0 ? min(max(((centre - from) * way).sum() / length, 0), 1) : 0
        let offset = centre - (from + way * share)
        let reach = max(radius, 0) + max(other, 0)
        return (offset * offset).sum() <= reach * reach
    }
}
