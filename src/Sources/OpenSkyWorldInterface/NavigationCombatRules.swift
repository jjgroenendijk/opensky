// What one combat movement adds to its path search.
// See docs/skyrim/ai/combat-path-search.md.

import simd

nonisolated public struct NavigationCombatRules: Equatable, Sendable {
    /// The area a fighter may not leave.
    public struct Area: Equatable, Sendable {
        public var centre: SIMD3<Float>
        /// With the fighter's own radius added.
        public var radius: Float

        public init(centre: SIMD3<Float>, radius: Float) {
            self.centre = centre
            self.radius = radius
        }

        public func holds(_ point: SIMD3<Float>) -> Bool {
            simd_distance(point, centre) <= radius
        }
    }

    /// No triangle with its centre further than this from the start is entered.
    public var searchLimit: Float?
    /// It counts only for a fighter that stands inside at the start.
    public var area: Area?
    /// The search runs also where a straight line would do.
    public var skipsStraightLine = false
    /// The walk takes the points of the search as they are.
    public var keepsPathPoints = false
    /// The running walk asks again, so its path is preferred.
    public var asksAgain = false
    /// The points of the path under way, for a walk that asks again.
    public var oldPath: [SIMD3<Float>] = []

    public init() {}
}
