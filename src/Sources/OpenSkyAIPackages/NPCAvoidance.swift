// Other actors' bodies as solid shapes for a walker, and the wait of a horse that tows a cart
// behind a body (docs/engine/opening-cart-ride.md#tullius-at-the-gate).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import simd

/// Another actor a mover should not walk through.
nonisolated public struct NPCNeighbour: Equatable, Sendable {
    public let key: ReferenceKey
    /// Feet, in the XY plane.
    public let position: SIMD2<Float>
    public let radius: Float
    /// How fast it moved in its last step, units a second.
    public var speed: Float = 0

    public init(key: ReferenceKey, position: SIMD2<Float>, radius: Float, speed: Float = 0) {
        self.key = key
        self.position = position
        self.radius = radius
        self.speed = speed
    }
}

nonisolated enum NPCAvoidance {
    /// Space kept between two capsules, world units.
    static let margin: Float = 8
    /// How far ahead, past touching, a neighbour starts to bend the walk.
    static let lookahead: Float = 96

    /// True when a body stands on the line ahead of a horse that tows a cart, within
    /// `lookahead`. The horse waits there: sliding round the body would leave its cart behind
    /// on the wrong side, and a cart may not overtake the actor it follows.
    static func blocksTow(
        direction: SIMD2<Float>,
        from position: SIMD2<Float>,
        radius: Float,
        neighbours: [NPCNeighbour]
    ) -> Bool {
        guard simd_length_squared(direction) > 0 else { return false }
        let forward = simd_normalize(direction)
        let left = SIMD2(-forward.y, forward.x)
        return neighbours.contains { neighbour in
            let offset = neighbour.position - position
            let clearance = radius + neighbour.radius + margin
            let ahead = simd_dot(offset, forward)
            return ahead > 0 && ahead < clearance + lookahead
                && abs(simd_dot(offset, left)) < clearance
        }
    }

    /// True when a neighbour stands on `waypoint` and the mover is as close as it can get.
    /// A marker taken by another actor counts as reached, or both would wait forever.
    static func isTaken(
        _ waypoint: SIMD2<Float>,
        from position: SIMD2<Float>,
        within reach: (radius: Float, tolerance: Float),
        neighbours: [NPCNeighbour]
    ) -> Bool {
        let (radius, tolerance) = reach
        return neighbours.contains { neighbour in
            let reach = radius + neighbour.radius + margin
            return simd_distance(neighbour.position, waypoint) < reach
                && simd_distance(position, waypoint) <= reach + tolerance
        }
    }

    /// How far below and above the mover's feet a neighbour's body reaches.
    static let bodyReach: (below: Float, above: Float) = (64, 256)

    /// `query` with each neighbour added as an upright capsule around `feetHeight`.
    static func solidBodies(
        _ neighbours: [NPCNeighbour],
        feetHeight: Float,
        query: @escaping WalkController.CollisionQuery
    ) -> WalkController.CollisionQuery {
        let bodies = neighbours.map { neighbour in
            let (x, y) = (neighbour.position.x, neighbour.position.y)
            let bottom = SIMD3(x, y, feetHeight - bodyReach.below)
            let top = SIMD3(x, y, feetHeight + bodyReach.above)
            let room = SIMD3<Float>(repeating: neighbour.radius)
            return StaticCollisionShape(
                reference: FormID(0),
                transform: matrix_identity_float4x4,
                geometry: .capsule(first: bottom, second: top, radius: neighbour.radius),
                bounds: ModelBounds(min: bottom - room, max: top + room)
            )
        }
        guard !bodies.isEmpty else { return query }
        return { bounds in query(bounds) + bodies.filter { $0.bounds.overlaps(bounds) } }
    }
}
