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
    /// `maximumActors`. A walker that steers by velocity obstacles leaves moving ones out.
    static func ahead(
        on path: [SIMD2<Float>], from walker: NPCNeighbour, neighbours: [NPCNeighbour],
        includesMovers: Bool = false
    ) -> [NPCNeighbour] {
        let watch = min(max(walker.speed * watchTime, watchRange.lowerBound), watchRange.upperBound)
            + walker.radius / 2
        let feet = walker.position
        let line = [feet] + path
        return neighbours.filter { neighbour in
            (includesMovers || neighbour.speed < standingSpeed)
                && simd_distance(neighbour.position, feet) <= watch + neighbour.radius
                && isAhead(neighbour.position, along: line)
        }
        .sorted { simd_distance($0.position, feet) < simd_distance($1.position, feet) }
        .prefix(maximumActors).map(\.self)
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
        var best = (distance: Float.greatestFiniteMagnitude, segment: 0, along: Float(0))
        for index in 0 ..< max(line.count - 1, 0) {
            let start = line[index]
            let segment = line[index + 1] - start
            let length = simd_length_squared(segment)
            let along = length > 0 ? min(max(simd_dot(point - start, segment) / length, 0), 1) : 0
            let distance = simd_distance(point, start + segment * along)
            if distance < best.distance {
                best = (distance, index, along)
            }
        }
        return best.segment > 0 || best.along > 0
    }
}
