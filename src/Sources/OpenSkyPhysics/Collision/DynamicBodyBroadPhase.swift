// Pairs of dynamic bodies whose bounding spheres overlap, found by sort and
// sweep along X instead of testing every pair. The pairs come back in the order
// the all-pairs loop visited them, so the solver sees the same contact order.

import simd

nonisolated enum DynamicBodyBroadPhase {
    /// Pairs `(first, second)` with `first < second`, at least one body awake,
    /// and touching bounding spheres, sorted by `first` then `second`.
    static func candidatePairs(
        _ bodies: [DynamicBody],
        admits: (Int, Int) -> Bool
    ) -> [(first: Int, second: Int)] {
        guard bodies.count > 1, bodies.contains(where: { !$0.isSleeping }) else { return [] }
        // A body is a large value, so the sweep reads only what it needs.
        let spheres = bodies.enumerated().map { index, body in
            Sphere(
                index: index, center: body.position, radius: body.definition.boundingRadius,
                isSleeping: body.isSleeping
            )
        }
        // A body with a non-finite bound passes no sphere test, so it leaves the sweep.
        let order = spheres.filter(\.lowerX.isFinite).sorted { $0.lowerX < $1.lowerX }
        var pairs: [(first: Int, second: Int)] = []
        for (position, body) in order.enumerated() {
            let upper = body.center.x + body.radius
            for other in order[(position + 1)...] {
                guard other.lowerX <= upper else { break }
                guard !body.isSleeping || !other.isSleeping else { continue }
                let reach = body.radius + other.radius
                guard simd_distance_squared(body.center, other.center) <= reach * reach
                else { continue }
                let pair = (
                    first: min(body.index, other.index), second: max(body.index, other.index)
                )
                if admits(pair.first, pair.second) {
                    pairs.append(pair)
                }
            }
        }
        return pairs.sorted { $0.first == $1.first ? $0.second < $1.second : $0.first < $1.first }
    }

    private struct Sphere {
        let index: Int
        let center: SIMD3<Float>
        let radius: Float
        let isSleeping: Bool
        let lowerX: Float

        init(index: Int, center: SIMD3<Float>, radius: Float, isSleeping: Bool) {
            self.index = index
            self.center = center
            self.radius = radius
            self.isSleeping = isSleeping
            lowerX = center.x - radius
        }
    }
}
