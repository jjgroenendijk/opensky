// Which standing actors a walker plans round, and the zones its new path avoids.
// See docs/skyrim/ai/navigation.md#blocked-walks.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated enum NPCActorAvoidance {
    /// An actor slower than this counts as standing, in units a second.
    static let standingSpeed: Float = 5
    /// `fAvoidNodeRadiusAdd` and `fAvoidNodeCost`.
    static let radiusAdd: Float = 11
    static let cost: Float = 24
    /// `iMaxActorsToAvoid`.
    static let maximumActors = 10
    /// `fMinAvoidanceRadius`, `fMaxAvoidanceRadius`, and `fAvoidanceTimeDelta`.
    static let watchRange: ClosedRange<Float> = 256 ... 512
    static let watchTime: Float = 3
    /// `fMaxTimeBlockedByActors`.
    static let blockedLimit: Float = 1
    /// `fDefaultAvoidNodeCost`: the zone just ahead of a stuck walker.
    static let stuckCost: Float = 32

    /// The actors a walker watches that lie ahead along `path`, nearest first, at most
    /// `maximumActors`.
    static func ahead(
        on path: [SIMD2<Float>], from walker: NPCNeighbour, neighbours: [NPCNeighbour]
    ) -> [NPCNeighbour] {
        let watch = min(max(walker.speed * watchTime, watchRange.lowerBound), watchRange.upperBound)
            + walker.radius / 2
        let feet = walker.position
        let line = [feet] + path
        return neighbours.filter { neighbour in
            simd_distance(neighbour.position, feet) <= watch + neighbour.radius
                && isAhead(neighbour.position, along: line)
        }
        .sorted { simd_distance($0.position, feet) < simd_distance($1.position, feet) }
        .prefix(maximumActors).map(\.self)
    }

    static func isStanding(_ actor: NPCNeighbour) -> Bool {
        actor.speed < standingSpeed
    }

    /// True when the walker's body on `line` would touch `actor`. An actor at the very end
    /// of the path does not count.
    static func isInTheWay(
        _ actor: NPCNeighbour, along line: [SIMD2<Float>], walkerRadius: Float
    ) -> Bool {
        let nearest = nearestPoint(to: actor.position, on: line)
        let isEnd = nearest.segment == line.count - 2 && nearest.along >= 1
        return !isEnd && nearest.distance < walkerRadius + actor.radius
    }

    /// A sphere round each actor at the height of `feetHeight`.
    static func zones(round actors: [NPCNeighbour], feetHeight: Float) -> [NavigationAvoidZone] {
        actors.map { actor in
            NavigationAvoidZone(
                center: SIMD3(actor.position, feetHeight), radius: actor.radius + radiusAdd,
                cost: cost
            )
        }
    }

    /// The zone one walker radius ahead of a stuck walker, the walker's radius across.
    static func stuckZone(
        feet: SIMD3<Float>, toward point: SIMD3<Float>, radius: Float
    ) -> NavigationAvoidZone? {
        let flat = SIMD2(point.x - feet.x, point.y - feet.y)
        guard simd_length(flat) > 0 else { return nil }
        let ahead = feet + SIMD3(simd_normalize(flat) * radius, 0)
        return NavigationAvoidZone(center: ahead, radius: radius, cost: stuckCost)
    }

    /// True when the nearest point of `line` to `point` lies past the line's first point:
    /// on a later segment, or further along the first one.
    static func isAhead(_ point: SIMD2<Float>, along line: [SIMD2<Float>]) -> Bool {
        let nearest = nearestPoint(to: point, on: line)
        return nearest.segment > 0 || nearest.along > 0
    }

    /// A point on a path: its segment, how far along it from 0 to 1, and how far away it is.
    private struct PathPlace {
        let distance: Float
        let segment: Int
        let along: Float
    }

    /// The place on `line` nearest to `point`.
    private static func nearestPoint(
        to point: SIMD2<Float>, on line: [SIMD2<Float>]
    ) -> PathPlace {
        var best = PathPlace(distance: .greatestFiniteMagnitude, segment: 0, along: 0)
        for index in 0 ..< max(line.count - 1, 0) {
            let start = line[index]
            let segment = line[index + 1] - start
            let length = simd_length_squared(segment)
            let along = length > 0 ? min(max(simd_dot(point - start, segment) / length, 0), 1) : 0
            let distance = simd_distance(point, start + segment * along)
            if distance < best.distance {
                best = PathPlace(distance: distance, segment: index, along: along)
            }
        }
        return best
    }
}

/// What a walker remembers of the actors ahead, which tells when it plans its path again.
nonisolated struct NPCAvoidanceMemory: Equatable, Sendable {
    /// Seconds after which a walker without velocity obstacles plans again round an actor
    /// that stays in the way.
    static let planAgainSeconds: Float = 1

    private struct Entry: Equatable {
        var isStanding: Bool
        var hasZone = false
        var secondsSincePlan: Float = 0
    }

    private var entries: [ReferenceKey: Entry] = [:]

    /// Notes the actors `ahead` this frame. True when one of them asks for a new path.
    /// `blocking` holds the ones in the way.
    mutating func needsPlan(
        ahead: [NPCNeighbour], blocking: Set<ReferenceKey>, usesVelocityObstacles: Bool,
        frameTime: Float
    ) -> Bool {
        for key in entries.keys {
            entries[key]?.secondsSincePlan += max(frameTime, 0)
        }
        var isNeeded = false
        for actor in ahead {
            let isStanding = NPCActorAvoidance.isStanding(actor)
            let known = entries[actor.key]
            let isBlocking = blocking.contains(actor.key)
            if usesVelocityObstacles {
                let hasZone = known?.hasZone == true
                isNeeded = isNeeded || (isStanding ? isBlocking && !hasZone : hasZone)
            } else {
                let isOverdue = (known?.secondsSincePlan ?? 0) > Self.planAgainSeconds
                isNeeded = isNeeded || known?.isStanding != isStanding || isBlocking && isOverdue
            }
            entries[actor.key, default: Entry(isStanding: isStanding)].isStanding = isStanding
        }
        return isNeeded
    }

    /// Notes a plan round the actors in `zoned`. Every other actor has no zone any more.
    mutating func notePlan(round zoned: [NPCNeighbour]) {
        let keys = Set(zoned.map(\.key))
        for key in entries.keys {
            entries[key]?.hasZone = keys.contains(key)
            if keys.contains(key) {
                entries[key]?.secondsSincePlan = 0
            }
        }
    }

    /// Forgets the actors that are no longer near, so a later meeting is a first sight.
    mutating func keepOnly(_ near: Set<ReferenceKey>) {
        entries = entries.filter { near.contains($0.key) }
    }
}
