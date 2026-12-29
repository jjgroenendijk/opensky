// A combat group and its search, as the state read shows them.

public import OpenSkyFormatsESM
import simd

nonisolated public struct CombatGroupReadout: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var place: SIMD3<Float>
        public var secondsLeft: Float

        public init(place: SIMD3<Float>, secondsLeft: Float) {
            self.place = place
            self.secondsLeft = secondsLeft
        }
    }

    public struct Search: Equatable, Sendable {
        public var points: [Point] = []
        /// Nil while the group knows no place to search.
        public var centre: SIMD3<Float>?
        public var radius: Float = 0
        public var triangleCount = 0
        public var seenCount = 0
        /// The load doors that a member went to.
        public var doors: [ReferenceKey] = []
        /// What each member does, by a short word.
        public var tasks: [ReferenceKey: String] = [:]

        public init() {}
    }

    public var id: Int
    public var members: [ReferenceKey]
    public var targets: [ReferenceKey]
    /// Nil while the group does not search.
    public var search: Search?
    /// What each member that flees or hides does, by a short word.
    public var escapes: [ReferenceKey: String] = [:]

    public init(id: Int, members: [ReferenceKey], targets: [ReferenceKey]) {
        self.id = id
        self.members = members
        self.targets = targets
    }
}
