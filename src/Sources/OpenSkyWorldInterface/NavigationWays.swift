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

/// A fighter's search for the first spot that fits, by the cheapest way.
nonisolated public struct NavigationSpotSearch: Equatable, Sendable {
    public var zones: [NavigationAvoidZone]
    public var rules: NavigationCombatRules
    public var estimate = NavigationSpotEstimate.none
    /// Without a spot that fits, the triangle with the least of the estimate left is taken.
    public var takesNearest = false

    public init(zones: [NavigationAvoidZone], rules: NavigationCombatRules) {
        self.zones = zones
        self.rules = rules
    }
}
