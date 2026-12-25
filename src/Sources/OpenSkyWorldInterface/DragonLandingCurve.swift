// The steps of a dragon's path from where it flies to the approach point of its landing
// clip, or past each point of an orbit. Pure. See
// docs/skyrim/world/dragon-landing.md#path-to-the-approach-point and
// docs/skyrim/world/dragon-package-flight.md#the-curve-of-an-orbit.

import Foundation
import simd

/// The numbers one landing curve is built with.
nonisolated public struct DragonLandingCurve: Equatable, Sendable {
    /// `r`: the flight radius times the scale. Each step is `2r` long.
    public var radius: Float
    /// Radians per second.
    public var turnRate: Float
    /// The larger of the movement type's forward speed and the dragon's own speed.
    public var speed: Float

    public init(radius: Float, turnRate: Float, speed: Float) {
        self.radius = radius
        self.turnRate = turnRate > 0 ? turnRate : .pi / 2
        self.speed = speed
    }

    /// Where the dragon starts: its feet, heading, and pitch.
    public struct Start: Equatable, Sendable {
        public var feet: SIMD3<Float>
        public var yaw: Float
        public var pitch: Float

        public init(feet: SIMD3<Float>, yaw: Float, pitch: Float) {
            self.feet = feet
            self.yaw = yaw
            self.pitch = pitch
        }

        /// At `goal`, facing the way it came from `last`: the next leg starts so.
        func moved(to goal: SIMD3<Float>, from last: SIMD3<Float>) -> Self {
            let line = goal - last
            guard simd_length(line) > 0.001 else { return Self(feet: goal, yaw: yaw, pitch: pitch) }
            return Self(
                feet: goal, yaw: atan2(line.y, line.x),
                pitch: asin(min(max(simd_normalize(line).z, -1), 1))
            )
        }
    }

    static let mostAwaySteps = 10
    static let mostPoints = 8192

    var step: Float {
        2 * radius
    }

    /// The most one step turns at `speed`, shared by heading and pitch.
    func turnPerStep(at speed: Float) -> Float {
        turnRate * step / max(step, speed)
    }

    /// The whole path: for each goal its curve points and the goal, then one point `2r` past
    /// the last goal along the last leg. `raise` lifts a point above the ground and stored
    /// heights.
    public func path(
        from start: Start, through goals: [SIMD3<Float>],
        raise: (SIMD3<Float>) -> SIMD3<Float>
    ) -> [SIMD3<Float>] {
        var points: [SIMD3<Float>] = []
        var place = start
        for goal in goals {
            let curve = leg(from: place, to: goal, raise: raise)
            points += curve + [goal]
            place = place.moved(to: goal, from: curve.last ?? place.feet)
        }
        let ahead = Self.direction(yaw: place.yaw, pitch: place.pitch) * step
        return points + [raise(place.feet + ahead)]
    }

    /// The curve points between `start` and one goal.
    private func leg(
        from start: Start, to goal: SIMD3<Float>, raise: (SIMD3<Float>) -> SIMD3<Float>
    ) -> [SIMD3<Float>] {
        guard simd_distance(start.feet, goal) > 0.1 else { return [] }
        let points = curve(from: start, to: goal, raise: raise)
        return goal.z < start.feet.z ? Self.smoothed([start.feet] + points + [goal]) : points
    }

    /// Tries with more steps away from the approach point and a tighter turn each time,
    /// then gives up with one point straight ahead.
    func curve(
        from start: Start, to approach: SIMD3<Float>, raise: (SIMD3<Float>) -> SIMD3<Float>
    ) -> [SIMD3<Float>] {
        var speed = speed
        let offset = approach - start.feet
        let wanted = remainder(atan2(offset.y, offset.x) - start.yaw, 2 * Float.pi)
        let closeAndAway = simd_length(offset) <= 4 * radius
            && abs(wanted) > turnPerStep(at: speed)
        for away in (closeAndAway ? 1 : 0) ... Self.mostAwaySteps {
            let turns = (away: away, speed: speed)
            if let points = attempt(from: start, to: approach, with: turns, raise: raise) {
                return points
            }
            speed = max(speed * 0.75, step)
        }
        return [raise(start.feet + Self.direction(yaw: start.yaw, pitch: start.pitch) * step)]
    }

    private struct Walk {
        var position: SIMD3<Float>
        var yaw: Float
        var pitch: Float
        var flat: Float
        var hasShrunk = false
        var stalls = 0
    }

    /// One attempt with `away` steps away from the approach point, turning as at `speed`.
    private func attempt(
        from start: Start, to approach: SIMD3<Float>, with turns: (away: Int, speed: Float),
        raise: (SIMD3<Float>) -> SIMD3<Float>
    ) -> [SIMD3<Float>]? {
        let away = turns.away
        let limit = turnPerStep(at: turns.speed)
        let line = approach - start.feet
        let awayDirection = -line
        var walk = Walk(
            position: start.feet, yaw: start.yaw, pitch: start.pitch,
            flat: Self.flatDistance(start.feet, approach)
        )
        var points: [SIMD3<Float>] = []
        while points.count <= Self.mostPoints {
            let index = points.count
            if index > 0 {
                let target = index <= away ? awayDirection : approach - walk.position
                Self.turn(&walk, toward: target, limit: limit)
            }
            let previous = walk.position
            let ahead = Self.direction(yaw: walk.yaw, pitch: walk.pitch) * step
            walk.position = raise(previous + ahead)
            Self.aim(&walk, from: previous)
            points.append(walk.position)
            if index >= away, simd_distance(walk.position, approach) <= 4 * radius {
                if points.count > 1, simd_distance(walk.position, approach) < step {
                    points.removeLast()
                }
                return points
            }
            // Steps away from the approach point do not count as steps that come no closer.
            let hasStalled = Self.stalled(&walk, approach, counts: index > away)
            if simd_dot(walk.position - approach, line) > 0 || hasStalled {
                return nil
            }
        }
        return nil
    }

    /// True on the third counted step that comes no closer, flat, once one has come closer.
    private static func stalled(
        _ walk: inout Walk, _ approach: SIMD3<Float>, counts: Bool
    ) -> Bool {
        let flat = flatDistance(walk.position, approach)
        defer { walk.flat = flat }
        guard counts else { return false }
        if flat < walk.flat {
            walk.hasShrunk = true
        } else if walk.hasShrunk {
            walk.stalls += 1
        }
        return walk.stalls >= 3
    }

    /// The larger of the heading and pitch errors takes up to `limit`; the other takes what
    /// is left, but never less than a quarter of it.
    private static func turn(_ walk: inout Walk, toward target: SIMD3<Float>, limit: Float) {
        guard simd_length(target) > 0.001 else { return }
        let yawError = remainder(atan2(target.y, target.x) - walk.yaw, 2 * Float.pi)
        let pitchError = asin(min(max(simd_normalize(target).z, -1), 1)) - walk.pitch
        let clamp = { (value: Float, most: Float) in min(max(value, -most), most) }
        if abs(yawError) >= abs(pitchError) {
            let yawTurn = clamp(yawError, limit)
            walk.yaw += yawTurn
            walk.pitch += clamp(pitchError, max(limit - abs(yawTurn), limit / 4))
        } else {
            let pitchTurn = clamp(pitchError, limit)
            walk.pitch += pitchTurn
            walk.yaw += clamp(yawError, max(limit - abs(pitchTurn), limit / 4))
        }
        walk.yaw = remainder(walk.yaw, 2 * Float.pi)
    }

    /// After a point is raised, the facing points at where it went.
    private static func aim(_ walk: inout Walk, from previous: SIMD3<Float>) {
        let moved = walk.position - previous
        guard simd_length(moved) > 0.001 else { return }
        walk.yaw = atan2(moved.y, moved.x)
        walk.pitch = asin(min(max(simd_normalize(moved).z, -1), 1))
    }

    /// From the end back to the start, a point lower than the next takes the mean height of
    /// its neighbours. The first and last entries are the start and the approach point.
    static func smoothed(_ points: [SIMD3<Float>]) -> [SIMD3<Float>] {
        var points = points
        for index in stride(from: points.count - 2, through: 1, by: -1)
            where points[index].z < points[index + 1].z
        {
            points[index].z = (points[index - 1].z + points[index + 1].z) / 2
        }
        return Array(points.dropFirst().dropLast())
    }

    static func direction(yaw: Float, pitch: Float) -> SIMD3<Float> {
        SIMD3(cos(yaw) * cos(pitch), sin(yaw) * cos(pitch), sin(pitch))
    }

    private static func flatDistance(_ lhs: SIMD3<Float>, _ rhs: SIMD3<Float>) -> Float {
        simd_distance(SIMD2(lhs.x, lhs.y), SIMD2(rhs.x, rhs.y))
    }
}
