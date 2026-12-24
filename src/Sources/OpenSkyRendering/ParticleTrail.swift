// The trail of a strip particle: the places where it has been, drawn as two flat ribbons
// that cross at 90 degrees. See docs/skyrim/rendering/particles.md#strips.

import OpenSkyFormatsCore
import simd

nonisolated struct ParticleTrail: Equatable, Sendable {
    struct Point: Equatable {
        var position: SIMD3<Float>
        var color: SIMD4<Float>
        /// The full width of the ribbons here.
        var width: Float
        var age: Float = 0

        init(position: SIMD3<Float>, color: SIMD4<Float> = SIMD4(repeating: 1), width: Float) {
            self.position = position
            self.color = color
            self.width = width
        }

        init(of particle: SimulatedParticle) {
            self.init(position: particle.position, color: particle.color, width: particle.radius)
        }
    }

    private static let pointsPerSecond: Float = 60
    private static let extraPoints = 3
    private static let ribbonCount = 2

    /// Oldest first.
    private(set) var points: [Point]
    /// The particle died: the trail gets no more points.
    private(set) var isCut = false
    /// The most points this trail has had.
    private(set) var mostPoints = 1
    private let limit: Int

    init(start: Point, limit: Int) {
        points = [start]
        self.limit = limit
    }

    static func life(pointCount: Int) -> Float {
        Float(pointCount) / pointsPerSecond
    }

    static func pointLimit(pointCount: Int) -> Int {
        pointCount + extraPoints
    }

    static func instanceLimit(pointCount: Int) -> Int {
        pointLimit(pointCount: pointCount) * ribbonCount
    }

    mutating func extend(to point: Point, deltaTime: Float, life: Float) {
        age(by: deltaTime, life: life)
        // The newest point follows the particle until the one before it is old enough.
        if points.count > 1, points[points.count - 2].age <= 1 / Self.pointsPerSecond {
            points[points.count - 1] = point
        } else {
            points.append(point)
        }
        points.removeFirst(max(points.count - limit, 0))
        mostPoints = max(mostPoints, points.count)
    }

    mutating func shrink(deltaTime: Float, life: Float) {
        isCut = true
        age(by: deltaTime, life: life)
    }

    mutating func move(by change: float4x4) {
        for index in points.indices {
            points[index].position = simd_make_float3(change * SIMD4(points[index].position, 1))
        }
    }

    /// Ages every point. The oldest end slides along its segment as it runs out.
    private mutating func age(by deltaTime: Float, life: Float) {
        for index in points.indices {
            points[index].age += deltaTime
        }
        guard let firstLive = points.firstIndex(where: { $0.age <= life }) else {
            points = []
            return
        }
        guard firstLive > 0 else { return }
        let next = points[firstLive]
        points.removeFirst(firstLive - 1)
        let share = (points[0].age - life) / (points[0].age - next.age)
        points[0].position += (next.position - points[0].position) * share
        points[0].age = life
    }

    /// Both ribbons as one instance per point, oldest first. Empty below two points.
    var instances: [ParticleGPUInstance] {
        guard points.count > 1 else { return [] }
        let sides = sides
        let step = 1 / Float(mostPoints - 1)
        return [sides.map(\.first), sides.map(\.second)].flatMap { ribbon in
            points.indices.map { index in
                ParticleGPUInstance(
                    positionSize: SIMD4(points[index].position, points[index].width),
                    color: points[index].color,
                    uvRect: SIMD4(
                        Float(index) * step, 0, RibbonMode.trailPoint,
                        index == points.count - 1 ? 1 : 0
                    ),
                    rotation: SIMD4(ribbon[index], 0)
                )
            }
        }
    }

    /// The side of each ribbon at each point.
    var sides: [TrailSides] {
        guard points.count > 1 else { return [] }
        var direction = Self.direction(points[0], points[1]) ?? SIMD3(0, 1, 0)
        var tangent = direction
        var current = TrailSides(along: tangent)
        var sides = [current, current]
        for index in points.indices.dropFirst(2) {
            let next = Self.direction(points[index - 1], points[index]) ?? direction
            let sum = next + direction
            let turned = simd_length(sum) > .ulpOfOne ? simd_normalize(sum) : tangent
            current.turn(from: tangent, to: turned)
            sides.append(current)
            tangent = turned
            direction = next
        }
        return sides
    }

    private static func direction(_ from: Point, _ to: Point) -> SIMD3<Float>? {
        let way = to.position - from.position
        let length = simd_length(way)
        return length > .ulpOfOne ? way / length : nil
    }
}

/// The unit directions in which the two ribbons of a trail are wide.
nonisolated struct TrailSides: Equatable {
    private static let up = simd_normalize(SIMD3<Float>(0, 0.1, 1))

    var first: SIMD3<Float>
    var second: SIMD3<Float>

    init(along tangent: SIMD3<Float>) {
        let side = simd_cross(Self.up, tangent)
        first = simd_length(side) > .ulpOfOne ? simd_normalize(side) : SIMD3(1, 0, 0)
        second = simd_cross(first, tangent)
    }

    /// Turns both by the shortest turn between two directions of travel.
    mutating func turn(from old: SIMD3<Float>, to new: SIMD3<Float>) {
        let turn = simd_quatf(from: old, to: new)
        first = turn.act(first)
        second = turn.act(second)
    }
}

nonisolated extension SimulatedParticle {
    /// Takes the trail to where the particle is now; nothing without one.
    mutating func extendTrail(deltaTime: Float, life: Float) {
        guard trail != nil else { return }
        let point = ParticleTrail.Point(of: self)
        trail?.extend(to: point, deltaTime: deltaTime, life: life)
    }
}
