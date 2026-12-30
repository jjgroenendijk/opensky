// Something that may hit or explode near an actor soon, and whether it touches the actor.
// Pure. See docs/skyrim/ai/danger-avoidance.md.

import Foundation
public import OpenSkyFormatsESM
import simd

/// A projectile in flight, or an object about to explode.
nonisolated public struct DangerThreat: Equatable, Sendable {
    public enum ThreatID: Hashable, Comparable, Sendable {
        case shot(Int)
        /// The flame that this actor breathes or casts.
        case flame(ReferenceKey)
        case object(ReferenceKey)
    }

    /// Added to the radius of every threat.
    public static let slack: Float = 16
    /// How far to each side of its facing an actor notices a threat.
    static let side: Float = 60 * .pi / 180

    public var id: ThreatID
    /// The actor that shot it, which it is no danger to.
    public var source: ReferenceKey?
    public var position: SIMD3<Float>
    /// Its travel in units a second. For a beam or a flame, the velocity of its shooter.
    public var velocity: SIMD3<Float>
    public var damage: Float
    /// Its radius now, with the slack.
    public var radius: Float
    /// Its radius at the start, with the slack. A sidestep has this length.
    public var startRadius: Float
    /// How much the radius grows for each unit of way.
    public var growth: Float = 0
    /// The whole length of a beam or a flame, which stands along it at once.
    public var reach: SIMD3<Float>?
    public var isBeam = false

    /// `radius` is the collision radius of a projectile, or the radius of an explosion.
    public init(
        id: ThreatID, source: ReferenceKey? = nil, position: SIMD3<Float>, velocity: SIMD3<Float>,
        damage: Float, radius: Float
    ) {
        self.id = id
        self.source = source
        self.position = position
        self.velocity = velocity
        self.damage = damage
        self.radius = radius + Self.slack
        startRadius = radius + Self.slack
    }
}

/// The upright capsule of the actor that looks at the threats.
nonisolated public struct DangerBody: Equatable, Sendable {
    public var key: ReferenceKey
    public var feet: SIMD3<Float>
    public var yaw: Float
    public var radius: Float
    public var height: Float

    public init(
        key: ReferenceKey, feet: SIMD3<Float>, yaw: Float, radius: Float, height: Float
    ) {
        self.key = key
        self.feet = feet
        self.yaw = yaw
        self.radius = radius
        self.height = height
    }
}

/// Where an actor's feet are over the time ahead, as straight parts.
nonisolated public struct DangerTrack: Equatable, Sendable {
    struct Leg: Equatable, Sendable {
        var start: SIMD3<Float>
        var velocity: SIMD3<Float>
        var seconds: Float
    }

    private(set) var legs: [Leg] = []

    public static func standing(at feet: SIMD3<Float>, seconds: Float) -> Self {
        moving(from: feet, velocity: .zero, seconds: seconds)
    }

    public static func moving(
        from feet: SIMD3<Float>, velocity: SIMD3<Float>, seconds: Float
    ) -> Self {
        Self(legs: [Leg(start: feet, velocity: velocity, seconds: seconds)])
    }

    /// Along `points` at `speed`. The actor stands at the last one for the rest of the time.
    public static func path(
        from feet: SIMD3<Float>, through points: [SIMD3<Float>], speed: Float, seconds: Float
    ) -> Self {
        var track = Self()
        var place = feet
        var left = seconds
        for point in points where speed > 0 && left > 0 {
            let way = point - place
            let length = simd_length(way)
            guard length > 0 else { continue }
            let time = min(length / speed, left)
            track.legs.append(Leg(start: place, velocity: way / length * speed, seconds: time))
            place += way / length * speed * time
            left -= time
        }
        if left > 0 {
            track.legs.append(Leg(start: place, velocity: .zero, seconds: left))
        }
        return track
    }

    /// The place at the end of the time.
    public var end: SIMD3<Float>? {
        legs.last.map { $0.start + $0.velocity * $0.seconds }
    }
}

nonisolated extension DangerThreat {
    /// Whether an actor looks toward the threat.
    public func isNoticed(by body: DangerBody) -> Bool {
        let way = body.feet - position
        let turn = atan2f(-way.y, -way.x) - body.yaw
        return abs(atan2f(sinf(turn), cosf(turn))) <= Self.side
    }

    /// Whether the threat touches `body` on `track`. It has to move toward where the body is now.
    public func hits(_ body: DangerBody, on track: DangerTrack) -> Bool {
        let way = body.feet + SIMD3(0, 0, body.height / 2) - position
        guard source != body.key, simd_dot(velocity, way) > 0 else { return false }
        var time: Float = 0
        for leg in track.legs {
            if clearance(of: body, on: leg, from: time) <= 0 {
                return true
            }
            time += leg.seconds
        }
        return false
    }

    /// The smallest gap to the body while it walks one part of its track.
    private func clearance(
        of body: DangerBody, on leg: DangerTrack.Leg, from start: Float
    ) -> Float {
        let speed = simd_length(velocity)
        return Self.least { share in
            let time = share * leg.seconds
            let feet = leg.start + leg.velocity * time
            let place = position + velocity * (start + time)
            guard let reach else {
                return gap(from: place, grown: speed * (start + time), to: body, at: feet)
            }
            let length = simd_length(reach)
            return Self.least { along in
                gap(from: place + reach * along, grown: length * along, to: body, at: feet)
            }
        }
    }

    private func gap(
        from point: SIMD3<Float>, grown way: Float, to body: DangerBody, at feet: SIMD3<Float>
    ) -> Float {
        let low = feet.z + body.radius
        let high = max(low, feet.z + body.height - body.radius)
        let nearest = SIMD3(feet.x, feet.y, min(max(point.z, low), high))
        return simd_distance(point, nearest) - body.radius - radius - growth * way
    }

    /// The least value of `gap` from 0 to 1. The distance to a body is convex along a straight
    /// path, so cutting the range by thirds finds it.
    private static func least(_ gap: (Float) -> Float) -> Float {
        var low: Float = 0
        var high: Float = 1
        for _ in 0 ..< 24 {
            let third = (high - low) / 3
            if gap(low + third) <= gap(high - third) {
                high -= third
            } else {
                low += third
            }
        }
        return min(gap((low + high) / 2), gap(0), gap(1))
    }
}

/// A destructible object that may explode soon.
nonisolated public struct ObjectDanger: Equatable, Sendable {
    /// Until when, on the clock of its owner.
    public var secondsLeft: Float
    public var damage: Float
    public var radius: Float

    public init(secondsLeft: Float, damage: Float, radius: Float) {
        self.secondsLeft = secondsLeft
        self.damage = damage
        self.radius = radius
    }
}
