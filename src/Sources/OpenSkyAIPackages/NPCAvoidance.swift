// Other actors' bodies as solid shapes for a walker, and the wait of a horse that tows a cart
// behind a body (docs/engine/opening-cart-ride.md#tullius-at-the-gate).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
public import OpenSkyPhysics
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
    /// Its movement on the ground plane, units a second.
    public var velocity = SIMD2<Float>.zero
    /// AI moves it: a walker of the movement runtime.
    public var isAIMoving = false
    /// Dead or dying.
    public var isDown = false
    /// The long body of a walker such as a horse, which collides with its end spheres and
    /// body capsule in place of an upright capsule of `radius`.
    public var longBody: NPCNeighbourLongBody?
    /// From the feet to the top of the body, when known.
    public var span: ClosedRange<Float>?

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
        let bodies = bodyShapes(neighbours, feetHeight: feetHeight)
        guard !bodies.isEmpty else { return query }
        return { bounds in query(bounds) + bodies.filter { $0.bounds.overlaps(bounds) } }
    }

    /// Each neighbour as a character controller shape around `feetHeight`.
    static func bodyShapes(
        _ neighbours: [NPCNeighbour], feetHeight: Float
    ) -> [StaticCollisionShape] {
        neighbours.flatMap { neighbour -> [StaticCollisionShape] in
            if let long = neighbour.longBody {
                return long.shapes()
            }
            let (x, y) = (neighbour.position.x, neighbour.position.y)
            let bottom = SIMD3(x, y, feetHeight - bodyReach.below)
            let top = SIMD3(x, y, feetHeight + bodyReach.above)
            return [NPCNeighbourLongBody.capsule(
                from: bottom, to: top, radius: neighbour.radius
            )]
        }
    }
}

/// A walking long body as another walker meets it: its shape, where its feet stand, and
/// which way it faces.
nonisolated public struct NPCNeighbourLongBody: Equatable, Sendable {
    public let shape: LongBodyShape
    public let feet: SIMD3<Float>
    public let yaw: Float

    public init(shape: LongBodyShape, feet: SIMD3<Float>, yaw: Float) {
        self.shape = shape
        self.feet = feet
        self.yaw = yaw
    }

    /// Each part's centre on the ground plane, with its radius.
    var footprint: [(centre: SIMD2<Float>, radius: Float)] {
        let ends = shape.endFeet(at: feet, yaw: yaw, lift: 0).map {
            (centre: SIMD2($0.x, $0.y), radius: shape.endRadius)
        }
        let body = shape.bodyBallFeet(at: feet, yaw: yaw).map {
            (centre: SIMD2($0.x, $0.y), radius: shape.bodyRadius)
        }
        return ends + body
    }

    /// The two end spheres and the body capsule as collision shapes.
    func shapes() -> [StaticCollisionShape] {
        let lift = SIMD3<Float>(0, 0, shape.endRadius)
        let ends = shape.endFeet(at: feet, yaw: yaw, lift: 0).map {
            Self.capsule(from: $0 + lift, to: $0 + lift, radius: shape.endRadius)
        }
        let balls = shape.bodyBallFeet(at: feet, yaw: yaw)
        let up = SIMD3<Float>(0, 0, shape.bodyRadius)
        guard let head = balls.first, let tail = balls.last else { return ends }
        return ends + [Self.capsule(from: head + up, to: tail + up, radius: shape.bodyRadius)]
    }

    /// A character controller's capsule, which other characters meet as a wall.
    static func capsule(
        from first: SIMD3<Float>, to second: SIMD3<Float>, radius: Float
    ) -> StaticCollisionShape {
        let room = SIMD3<Float>(repeating: radius)
        var shape = StaticCollisionShape(
            reference: FormID(0),
            transform: matrix_identity_float4x4,
            geometry: .capsule(first: first, second: second, radius: radius),
            bounds: ModelBounds(
                min: simd_min(first, second) - room,
                max: simd_max(first, second) + room
            )
        )
        shape.isCharacterController = true
        return shape
    }
}
