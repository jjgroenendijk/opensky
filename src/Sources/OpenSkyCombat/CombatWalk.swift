// A walk that a fighter's movement asks the world for, and what a straight line of it meets.
// See docs/skyrim/combat/movement.md#the-tests-of-every-move.

import Foundation
public import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

nonisolated public struct CombatWalk: Equatable, Sendable {
    /// Ground a path goes round where it can.
    public struct Zone: Equatable, Sendable {
        public var centre: SIMD3<Float>
        public var radius: Float
        public var cost: Float
    }

    public var goal: SIMD3<Float>
    /// The points it passes before the goal.
    public var via: [SIMD3<Float>] = []
    public var avoids: Zone?
    public var pace: CombatPace?
    /// A path that ends further than this from the goal is refused.
    public var tolerance: Float = CombatPathTolerance.least

    public init(to goal: SIMD3<Float>, pace: CombatPace? = nil) {
        self.goal = goal
        self.pace = pace
    }
}

/// How far a straight walk gets on the navmesh.
nonisolated public enum CombatStraightWay: Equatable, Sendable {
    /// The whole line is free, or no navmesh is under its start.
    case free
    /// The body stops here.
    case stopped(at: SIMD3<Float>)
    /// The line starts in water.
    case refused
}

/// One other actor that may stand in a straight walk.
nonisolated struct CombatBystander: Equatable, Sendable {
    var place: SIMD3<Float>
    var radius: Float
}

nonisolated enum CombatStraightWalk {
    /// Where a body of `radius` stops on the flat line from `start` to `goal` before the first
    /// of `others`. One it already touches counts only when the walk goes toward it.
    static func end(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float,
        others: [CombatBystander]
    ) -> SIMD3<Float> {
        let line = SIMD2(goal.x - start.x, goal.y - start.y)
        let length = simd_length(line)
        guard length > 0 else { return goal }
        let way = line / length
        var free = length
        for other in others {
            let offset = SIMD2(other.place.x - start.x, other.place.y - start.y)
            let along = simd_dot(offset, way)
            let room = radius + other.radius
            let square = simd_length_squared(offset) - along * along
            guard along > 0, square < room * room else { continue }
            free = min(free, max(along - (room * room - square).squareRoot(), 0))
        }
        return start + (goal - start) * (free / length)
    }
}
