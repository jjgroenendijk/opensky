// The test of a velocity against the moved chains of open navmesh edges. See
// docs/skyrim/ai/velocity-obstacles.md#open-navmesh-edges.

import simd

nonisolated enum VelocityObstacleEdges {
    /// The line along `velocity` crosses a chain from the walkable side within `seconds`, or
    /// it crosses nothing and `point` is not on the walkable side of the nearest piece.
    static func block(
        _ chains: [[SIMD2<Float>]], from point: SIMD2<Float>, velocity: SIMD2<Float>,
        seconds: Float
    ) -> Bool {
        let pieces = chains.flatMap { zip($0, $0.dropFirst()) }
        if let time = pieces.compactMap({ crossing(of: $0, from: point, along: velocity) }).min() {
            return time < seconds
        }
        let nearest = pieces.min { distance(to: $0, from: point) < distance(to: $1, from: point) }
        return nearest.map { !isWalkable(point, beside: $0) } ?? false
    }

    /// When a line from `point` along `velocity` crosses `piece` outward; nil when it does not.
    static func crossing(
        of piece: (SIMD2<Float>, SIMD2<Float>), from point: SIMD2<Float>,
        along velocity: SIMD2<Float>
    ) -> Float? {
        let along = piece.1 - piece.0
        let outward = cross(along, velocity)
        guard outward < 0, isWalkable(point, beside: piece) else { return nil }
        let offset = piece.0 - point
        let time = cross(offset, along) / cross(velocity, along)
        let share = cross(offset, velocity) / cross(velocity, along)
        return time >= 0 && (0 ... 1).contains(share) ? time : nil
    }

    private static func isWalkable(
        _ point: SIMD2<Float>, beside piece: (SIMD2<Float>, SIMD2<Float>)
    ) -> Bool {
        cross(piece.1 - piece.0, point - piece.0) >= 0
    }

    private static func distance(
        to piece: (SIMD2<Float>, SIMD2<Float>), from point: SIMD2<Float>
    ) -> Float {
        let along = piece.1 - piece.0
        let length = simd_length_squared(along)
        let share = length > 0 ? min(max(simd_dot(point - piece.0, along) / length, 0), 1) : 0
        return simd_distance(point, piece.0 + along * share)
    }

    private static func cross(_ lhs: SIMD2<Float>, _ rhs: SIMD2<Float>) -> Float {
        lhs.x * rhs.y - lhs.y * rhs.x
    }
}
