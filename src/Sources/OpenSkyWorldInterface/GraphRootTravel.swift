// The world travel a behavior graph's clips and tweener gave one actor over some updates.

import simd

/// Root travel in world space: a move, the vertical part included, and a turn.
nonisolated public struct GraphRootTravel: Equatable, Sendable {
    public var displacement: SIMD3<Float>
    /// Counter-clockwise about +Z, radians.
    public var yawTurn: Float
    /// The graph's `Speed` times the actor's scale while the graph sets `bSpeedSynced`:
    /// the speed the actor then moves along its path.
    public var syncedSpeed: Float?

    public static let zero = Self(displacement: .zero, yawTurn: 0)

    public init(displacement: SIMD3<Float>, yawTurn: Float) {
        self.displacement = displacement
        self.yawTurn = yawTurn
    }

    public static func + (lhs: Self, rhs: Self) -> Self {
        var sum = Self(
            displacement: lhs.displacement + rhs.displacement, yawTurn: lhs.yawTurn + rhs.yawTurn
        )
        sum.syncedSpeed = rhs.syncedSpeed ?? lhs.syncedSpeed
        return sum
    }
}
