// What a save keeps of the package of an actor no loaded cell holds, besides its steps
// (docs/skyrim/actors/unloaded-actors.md#new-game-enabling-and-saves).

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// A cell and a point in it, loaded or not.
nonisolated public struct SavedPackagePlace: Equatable, Sendable {
    /// The reference the place is near.
    public struct Reference: Equatable, Sendable {
        public let key: ReferenceKey
        /// The raw value of `PackagePlaceReference.Kind`.
        public let kind: UInt8
        public let endHeading: Float?

        public init(key: ReferenceKey, kind: UInt8, endHeading: Float? = nil) {
            self.key = key
            self.kind = kind
            self.endHeading = endHeading
        }
    }

    public let location: CellSceneLocation
    /// The worldspace editor ID of an exterior `location`; nil for an interior.
    public let worldspace: String?
    public let point: SIMD3<Float>
    public var radius: Float = 0
    public var heading: Float?
    public var reference: Reference?

    public init(location: CellSceneLocation, worldspace: String?, point: SIMD3<Float>) {
        self.location = location
        self.worldspace = worldspace
        self.point = point
    }
}

/// The walk of an unloaded actor.
nonisolated public struct SavedPackageWalk: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public let place: SavedPackagePlace
        /// The actor comes out of a load door here.
        public let isArrival: Bool

        public init(place: SavedPackagePlace, isArrival: Bool) {
            self.place = place
            self.isArrival = isArrival
        }
    }

    public let goal: SavedPackagePlace
    /// How near the goal the walk stops.
    public let radius: Float
    /// The path left. Empty when its search had not run.
    public let points: [Point]

    public init(goal: SavedPackagePlace, radius: Float, points: [Point]) {
        self.goal = goal
        self.radius = radius
        self.points = points
    }
}

nonisolated public struct SavedUnloadedRun: Equatable, Sendable {
    /// Where the actor stood when the package began.
    public let start: SavedPackagePlace
    public let walk: SavedPackageWalk?
    /// The game second of the last update; nil before the first one.
    public let updatedAt: Double?
    /// The actor runs, and does not walk.
    public let runs: Bool

    public init(
        start: SavedPackagePlace, walk: SavedPackageWalk?, updatedAt: Double?, runs: Bool
    ) {
        self.start = start
        self.walk = walk
        self.updatedAt = updatedAt
        self.runs = runs
    }
}
