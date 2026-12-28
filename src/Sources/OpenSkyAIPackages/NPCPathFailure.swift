// What the game does with a path that failed: it counts the failures at one spot, and after
// three it may move the actor along a fallback path. See docs/skyrim/ai/failed-paths.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyRenderCore
public import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// One failed path of a walker.
nonisolated public struct NPCPathFailure: Equatable, Sendable {
    public enum Cause: String, Equatable, Sendable {
        case noPath
        case stuck
        case offPath
        case heldByActors
        case shortPath
    }

    public let cause: Cause
    public let feet: SIMD3<Float>
    public let cell: CellSceneLocation?
    /// Where the failed path was asked from, and the point it was asked to.
    public let start: SIMD3<Float>
    public let goal: SIMD3<Float>
    /// The next load door on the failed path, which ends the leg the walker was on.
    public var door: SIMD3<Float>?
    /// The space of a goal that may lie behind load doors.
    public var targetSpace: NavigationTargetSpace?
    /// The place just ahead of a stuck walker, which its next request avoids.
    public let zone: NavigationAvoidZone?
    public let isCombat: Bool

    public init(
        cause: Cause, feet: SIMD3<Float>, cell: CellSceneLocation?, goal: SIMD3<Float>,
        start: SIMD3<Float>? = nil, zone: NavigationAvoidZone? = nil, isCombat: Bool = false
    ) {
        self.cause = cause
        self.feet = feet
        self.cell = cell
        self.goal = goal
        self.start = start ?? feet
        self.zone = zone
        self.isCombat = isCombat
    }
}

/// How a navmesh walk of an actor ended.
nonisolated public enum NPCPathOutcome: Equatable, Sendable {
    case completed
    case failed(NPCPathFailure)
}

nonisolated public enum NPCPathFallbackRule {
    /// `iWarpMaxPathFailureCount`.
    public static let failureLimit = 3
    /// `fMinFailureDistance`: failures further apart than this do not add up.
    public static let sameSpotDistance: Float = 50
    /// The actor moves this long after the point is known, or sooner when nobody sees it.
    public static let waitSeconds: Float = 5
    /// The point lies this far along the path from the actor's side.
    public static let pointDistance: Float = 100
    /// The radius of the thin actor whose path shows that no move is needed.
    public static let thinRadius: Float = 5
    /// The path to the actor avoids this many others within this distance.
    public static let zoneLimit = 32
    public static let zoneReach: Float = 512

    /// The count after a failure at `feet` in `space`.
    public static func counting(
        _ previous: PathFailureState?, at feet: SIMD3<Float>, in space: SceneSpace?
    ) -> PathFailureState {
        let adds = previous.map {
            SceneSpace.match($0.space, space) && simd_distance($0.place, feet) <= sameSpotDistance
        } ?? false
        return PathFailureState(
            count: (adds ? previous?.count ?? 0 : 0) + 1, place: feet, space: space
        )
    }

    /// The zones round the other actors near `feet`, each with its radius as its cost.
    public static func zones(
        round actors: [NPCNeighbour], near feet: SIMD3<Float>
    ) -> [NavigationAvoidZone] {
        let flat = SIMD2(feet.x, feet.y)
        return actors
            .map { (actor: $0, distance: simd_distance($0.position, flat)) }
            .filter { $0.distance <= zoneReach }
            .sorted { ($0.distance, $0.actor.key) < ($1.distance, $1.actor.key) }
            .prefix(zoneLimit)
            .map { entry in
                let radius = NPCActorAvoidance.avoidRadius(of: entry.actor)
                return NavigationAvoidZone(
                    center: SIMD3(entry.actor.position, feet.z), radius: radius, cost: radius,
                    isHard: true
                )
            }
    }

    /// The point `pointDistance` along `points` from their end back to their start.
    public static func point(along points: [SIMD3<Float>]) -> SIMD3<Float>? {
        var left = pointDistance
        let back = Array(points.reversed())
        for (from, to) in zip(back, back.dropFirst()) {
            let length = simd_distance(from, to)
            if length >= left, length > 0 {
                return from + (to - from) * (left / length)
            }
            left -= length
        }
        return back.last
    }
}

/// The main camera as the fallback asks it whether anybody can see a point.
nonisolated public struct NPCFallbackCamera: Sendable {
    public let eye: SIMD3<Float>
    public let forward: SIMD3<Float>
    public let up: SIMD3<Float>
    public let frustum: Frustum

    public init(eye: SIMD3<Float>, forward: SIMD3<Float>, up: SIMD3<Float>, frustum: Frustum) {
        self.eye = eye
        self.forward = forward
        self.up = up
        self.frustum = frustum
    }

    /// Whether a sphere of `radius` that stands on `point` is off the picture. The game also
    /// takes a sphere wholly in the lower half for one, and never a point behind the camera.
    public func misses(standingOn point: SIMD3<Float>, radius: Float) -> Bool {
        let centre = point + SIMD3(0, 0, radius)
        let offset = centre - eye
        guard simd_dot(offset, forward) > 0 else { return false }
        let planes = [frustum.left, frustum.right, frustum.top, frustum.bottom, frustum.far]
        return planes.contains { simd_dot($0, SIMD4(centre, 1)) < -radius }
            || simd_dot(offset, up) < -radius
    }
}

extension PathFallbackMove {
    public func isDue(isSeen: Bool) -> Bool {
        seconds >= NPCPathFallbackRule.waitSeconds || !isSeen
    }
}

/// What the session tells the fallback about an actor, and where its count is kept.
public struct NPCPathFallbackHooks {
    /// The loading screen covers the world, so the cells change.
    public var isLoading: () -> Bool
    /// The actor in dialogue with the player.
    public var talker: () -> ReferenceKey?
    /// The actor is dead, on the ground, or in a paired animation, so its move and the
    /// clock of the move wait.
    public var holdsStill: (ReferenceKey) -> Bool
    /// Takes the actor off its furniture at once, with no exit clip.
    public var leaveSeat: (ReferenceKey) -> Void
    /// The renderer drew the actor in the last frame.
    public var isDrawn: (ReferenceKey) -> Bool
    public var camera: () -> NPCFallbackCamera?
    public var failures: (ReferenceKey) -> PathFailureState?
    /// Nil clears the count.
    public var setFailures: (ReferenceKey, PathFailureState?, CellSceneLocation?) -> Void
    /// The saved states once after each load, nil while no new save was loaded.
    public var takeLoaded: () -> [ReferenceKey: PathFailureState]?

    public init(
        isLoading: @escaping () -> Bool,
        talker: @escaping () -> ReferenceKey?,
        holdsStill: @escaping (ReferenceKey) -> Bool,
        leaveSeat: @escaping (ReferenceKey) -> Void,
        isDrawn: @escaping (ReferenceKey) -> Bool,
        camera: @escaping () -> NPCFallbackCamera?,
        failures: @escaping (ReferenceKey) -> PathFailureState?,
        setFailures: @escaping (ReferenceKey, PathFailureState?, CellSceneLocation?) -> Void,
        takeLoaded: @escaping () -> [ReferenceKey: PathFailureState]?
    ) {
        self.isLoading = isLoading
        self.talker = talker
        self.holdsStill = holdsStill
        self.leaveSeat = leaveSeat
        self.isDrawn = isDrawn
        self.camera = camera
        self.failures = failures
        self.setFailures = setFailures
        self.takeLoaded = takeLoaded
    }
}

extension NPCMovementRuntime {
    /// The ends of navmesh walks since the last call, in the order they came.
    public mutating func takePathOutcomes() -> [(actor: ReferenceKey, outcome: NPCPathOutcome)] {
        defer { pathOutcomes = [] }
        return pathOutcomes
    }

    mutating func notePathOutcome(of mover: NPCMover) {
        guard !mover.followsStaticPath else { return }
        if let failure = mover.failure {
            pathOutcomes.append((mover.actor, .failed(failure)))
        } else if mover.state == .arrived {
            pathOutcomes.append((mover.actor, .completed))
        }
    }
}
