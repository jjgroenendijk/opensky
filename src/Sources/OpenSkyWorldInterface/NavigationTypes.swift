public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
import simd

nonisolated public struct NavigationTriangleID: Hashable, Comparable, Sendable {
    public let navmesh: FormID
    public let triangle: Int

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.navmesh.rawValue, lhs.triangle) < (rhs.navmesh.rawValue, rhs.triangle)
    }

    public init(
        navmesh: FormID,
        triangle: Int
    ) {
        self.navmesh = navmesh
        self.triangle = triangle
    }
}

nonisolated public struct NavigationDoorCrossing: Equatable, Sendable {
    public let door: FormID
    /// Index into `NavigationPath.waypoints` at which the door is used.
    public let waypointIndex: Int

    public init(
        door: FormID,
        waypointIndex: Int
    ) {
        self.door = door
        self.waypointIndex = waypointIndex
    }
}

/// A jump up or a drop down a navmesh ledge link. The mover jumps from the waypoint
/// at `waypointIndex` to the next one.
nonisolated public struct NavigationLedgeCrossing: Equatable, Sendable {
    public let waypointIndex: Int

    public init(
        waypointIndex: Int
    ) {
        self.waypointIndex = waypointIndex
    }
}

nonisolated public struct NavigationPathStats: Equatable, Sendable {
    public let nodesExpanded: Int
    public let corridorTriangleCount: Int

    public init(
        nodesExpanded: Int,
        corridorTriangleCount: Int
    ) {
        self.nodesExpanded = nodesExpanded
        self.corridorTriangleCount = corridorTriangleCount
    }
}

/// The slopes of the curve at the two ends of one stretch of a path
/// (docs/skyrim/ai/following-a-path.md#the-curve). Two zero slopes make a straight line.
nonisolated public struct NavigationPathSlope: Equatable, Sendable {
    public var start: SIMD3<Float>
    public var end: SIMD3<Float>

    public init(start: SIMD3<Float> = .zero, end: SIMD3<Float> = .zero) {
        self.start = start
        self.end = end
    }
}

nonisolated public struct NavigationPath: Equatable, Sendable {
    public let waypoints: [SIMD3<Float>]
    public let doorCrossings: [NavigationDoorCrossing]
    public let stats: NavigationPathStats

    /// Kept with the result so unload/rebuild invalidation is exact rather
    /// than tied to a global graph generation.
    public let corridor: [NavigationTriangleID]
    public let cellSequences: [CellSceneLocation: UInt64]
    public let target: SIMD3<Float>
    public var ledgeCrossings: [NavigationLedgeCrossing] = []
    /// Navmeshes the path crosses in straight lines, because they were not loaded.
    public var pendingNavmeshes: [FormID] = []
    /// The search did not reach the goal, and the path stops outside the goal radius.
    public var isIncomplete = false
    /// One for each stretch between two waypoints, or empty for a path of straight lines.
    public var slopes: [NavigationPathSlope] = []

    public init(
        waypoints: [SIMD3<Float>],
        doorCrossings: [NavigationDoorCrossing],
        stats: NavigationPathStats,
        corridor: [NavigationTriangleID],
        cellSequences: [CellSceneLocation: UInt64],
        target: SIMD3<Float>,
        ledgeCrossings: [NavigationLedgeCrossing] = []
    ) {
        self.waypoints = waypoints
        self.doorCrossings = doorCrossings
        self.stats = stats
        self.corridor = corridor
        self.cellSequences = cellSequences
        self.target = target
        self.ledgeCrossings = ledgeCrossings
    }
}

/// A sphere, or a capsule round the segment from `start` to `end`, that a path goes
/// round. A step to a point at distance d below the radius r costs
/// 1 + (1 - d²/r²) x `cost` times as much, summed over the zones.
/// The interior or the worldspace a walk's goal lies in, when the walker may stand in
/// another one.
nonisolated public enum NavigationTargetSpace: Equatable, Sendable {
    case interior(FormID)
    case world(FormID)

    /// Whether a navmesh at `location` lies in this space.
    public func holds(_ location: NavmeshLocation?) -> Bool {
        switch (self, location) {
        case let (.interior(cell), .interior(other)?): cell == other
        case let (.world(world), .exterior(other, _, _)?): world == other
        default: false
        }
    }
}

nonisolated public struct NavigationAvoidZone: Equatable, Sendable {
    public let start: SIMD3<Float>
    public let end: SIMD3<Float>
    public let radius: Float
    public let cost: Float
    /// No line of a path crosses it; a soft one can be crossed at an extra cost.
    public var isHard = false
    /// No step of a combat path goes in
    /// (docs/skyrim/ai/combat-path-search.md#closed-ground).
    public var isClosed = false
    /// The walker's path radius is taken off the radius.
    public var leavesRoomForWalker = false

    public init(center: SIMD3<Float>, radius: Float, cost: Float, isHard: Bool = false) {
        self.init(from: center, to: center, radius: radius, cost: cost)
        self.isHard = isHard
    }

    public init(from start: SIMD3<Float>, to end: SIMD3<Float>, radius: Float, cost: Float) {
        self.start = start
        self.end = end
        self.radius = radius
        self.cost = cost
    }

    /// The zone for a walker with this path radius.
    public func fitted(to pathRadius: Float) -> Self {
        guard leavesRoomForWalker else { return self }
        var zone = Self(from: start, to: end, radius: max(radius - pathRadius, 0), cost: cost)
        (zone.isHard, zone.isClosed) = (isHard, isClosed)
        return zone
    }

    /// The extra cost share at `point`: 0 outside the zone or for a zone of no radius.
    public func extra(at point: SIMD3<Float>) -> Float {
        guard radius > 0 else { return 0 }
        let segment = end - start
        let length = simd_length_squared(segment)
        let along = length > 0 ? simd_clamp(simd_dot(point - start, segment) / length, 0, 1) : 0
        let distance = simd_distance_squared(point, start + segment * along)
        let radiusSquared = radius * radius
        guard distance < radiusSquared else { return 0 }
        return (1 - distance / radiusSquared) * cost
    }
}

/// What one walk adds to the rules of every walk.
nonisolated public struct WalkLimits: Equatable, Sendable {
    /// The actor that the walker does not steer or plan round, such as the one it follows.
    public var ignoredActor: ReferenceKey?
    /// Places that each path of the walk goes round. They do not move.
    public var zones: [NavigationAvoidZone] = []
    public var allowsPartial = true
    /// The way the walker looks at the goal, a unit vector.
    public var goalFacing: SIMD2<Float>?
    /// The walk goes on to the goal itself, not only into its radius, as to an idle marker.
    public var endsExactly = false
    /// The walker flees. Without a door, its path finds its own goal.
    public var flight: NavigationFlight?
    /// The point a fighter keeps its face on while it walks.
    public var facePoint: SIMD3<Float>?
    /// Points the path passes before its goal.
    public var via: [SIMD3<Float>] = []
    public var combat = NavigationCombatRules()

    public init(ignoring actor: ReferenceKey? = nil) {
        ignoredActor = actor
    }
}

nonisolated public enum NavigationPathMiss: Equatable, Sendable {
    case startProjection
    case targetProjection
    case disconnected
}

/// Who may enter water triangles (docs/skyrim/ai/navigation.md#search). Only the triangle a
/// step enters is tested, so a path may leave the kind it starts on.
nonisolated public enum NavigationWaterAccess: Equatable, Sendable {
    /// Walks, and swims or flies: every triangle, with the water cost factors.
    case walksAndSwims
    /// Walks only: no step enters water.
    case landOnly
    /// Cannot walk: every step enters water.
    case waterOnly

    /// Whether a step may enter a triangle with or without the water flag.
    public func enters(water isWater: Bool) -> Bool {
        switch self {
        case .walksAndSwims: true
        case .landOnly: !isWater
        case .waterOnly: isWater
        }
    }
}

nonisolated public enum NavigationPathResult: Equatable, Sendable {
    case path(NavigationPath)
    case miss(NavigationPathMiss)
}

nonisolated public struct NavigationPathQuery: Equatable, Sendable {
    /// Default bounded projection radius in engine units.
    public static let defaultProjectionRadius: Float = 256
    /// A tracked target must move this far before its path needs rebuilding.
    public static let defaultTargetMoveTolerance: Float = 64

    public let start: SIMD3<Float>
    public var target: SIMD3<Float>
    public var capsuleRadius: Float
    /// The height of the actor's box; a path over uneven ground gets more points for a
    /// smaller actor.
    public var bodyHeight: Float = 128
    /// The actor fights: its request follows docs/skyrim/ai/navigation-off-mesh.md#combat-paths.
    public var isCombat = false
    /// What the fighter's movement adds to its search.
    public var combat = NavigationCombatRules()
    /// Large-actor pathing: the path keeps off triangles marked "no large creatures".
    public var largeActor: Bool
    /// False for a race with `DATA` flag `0x100000`: the path takes no door.
    public var opensDoors = true
    /// True for a race with `DATA` flag `0x80000000`: preferred triangles cost more.
    public var avoidsPreferred = false
    /// Which triangles a step may enter by their water flag.
    public var water = NavigationWaterAccess.walksAndSwims
    /// Doors the door check refuses, and how a Minimal Use door costs.
    public var doors = NavigationDoorRules()
    /// The goal asks for a facing, so the search runs without a straight line first.
    public var asksFacing = false
    /// The way the walker looks at the goal, a unit vector.
    public var goalFacing: SIMD2<Float>?
    /// The heading a walker that does not stand starts with, and the radius of its turn.
    public var startHeading: SIMD2<Float>?
    public var turningRadius: Float = 0
    /// Places the path goes round: a step that ends inside one costs more.
    public var avoidZones: [NavigationAvoidZone] = []
    /// Points the path passes before `target`.
    public var via: [SIMD3<Float>] = []
    /// The walker flees. Without a door, the search picks the goal and `target` counts for nothing.
    public var flight: NavigationFlight?
    /// A path may stop short of the target.
    public var allowsPartial = true
    /// How close to the target counts as there. A search that misses the target may
    /// still use a path that ends near it (docs/skyrim/ai/navigation.md#search).
    public var goalRadius: Float = 0
    /// The goal radius of an actor's request that names none, or one of 0 or less.
    public static let actorGoalRadius: Float = 35
    /// The interior or worldspace `target` lies in, when that may be another than the start's:
    /// the route then reaches it through load doors (docs/skyrim/ai/npc-door-travel.md).
    public var targetSpace: NavigationTargetSpace?

    public init(
        start: SIMD3<Float>,
        target: SIMD3<Float>,
        capsuleRadius: Float = PlayerCapsule.standard.radius,
        largeActor: Bool = false
    ) {
        self.start = start
        self.target = target
        self.capsuleRadius = max(0, capsuleRadius)
        self.largeActor = largeActor
    }

    /// An actor with a larger path radius than this is a large one.
    static let largestSmallRadius: Float = 80
    /// The path radius is at least this.
    public static let leastRadius: Float = 16

    /// The walker's path radius, half the width of its box, and the height of its box
    /// (docs/skyrim/ai/navigation-off-mesh.md#the-straight-line-check).
    public mutating func setBody(radius: Float, height: Float) {
        capsuleRadius = max(radius, Self.leastRadius)
        bodyHeight = height
        largeActor = capsuleRadius > Self.largestSmallRadius
    }
}

nonisolated public enum NPCMoveCommandResult: Equatable, Sendable {
    case started
    case actorNotResident
    /// The actor's race has `DATA` flag `0x200`.
    case immobile
    case noPath(NavigationPathMiss)
    /// The player rides the actor, so nothing else walks it.
    case ridden
    /// The actor is dead, so its body alone moves it.
    case dead
}
