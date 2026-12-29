// What a fighter's moves ask the navmesh: how far a straight walk gets, and which of many
// places a path reaches first. See docs/skyrim/combat/movement.md#the-tests-of-every-move.

import simd

/// How far a straight walk gets.
nonisolated public enum NavigationStraightWay: Equatable, Sendable {
    /// The whole line is free, or nothing checks it because no navmesh is under its start.
    case free
    /// The body stops here.
    case stopped(at: SIMD3<Float>)
    /// The line starts in water.
    case refused
}

/// A search for the first spot that fits, by the cheapest way.
nonisolated public struct NavigationSpotSearch: Equatable, Sendable {
    /// No step comes nearer to `centre` than `leastDistance`, measured flat.
    public var centre: SIMD3<Float>
    public var leastDistance: Float
    /// The greatest flat length of the way.
    public var lengthLimit: Float?

    public init(centre: SIMD3<Float>, leastDistance: Float, lengthLimit: Float? = nil) {
        self.centre = centre
        self.leastDistance = leastDistance
        self.lengthLimit = lengthLimit
    }

    public func allows(_ point: SIMD3<Float>) -> Bool {
        simd_distance(SIMD2(point.x, point.y), SIMD2(centre.x, centre.y)) >= leastDistance
    }
}
