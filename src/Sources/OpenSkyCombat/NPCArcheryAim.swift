// How an NPC archer aims: it leads a moving target, its tracker adds noise to the aim
// point, and the shot leaves inside a spread cone that narrows with Archery skill.
// Read from the game program; see docs/skyrim/combat/npc-aim.md.

import Foundation
public import OpenSkyConditions
import simd

nonisolated public enum NPCArcheryAim {
    /// The lead is refined at most this many times.
    public static let leadIterations = 10
    /// The lead stops once the flight time changes by less than this, in seconds.
    public static let leadTolerance: Float = 0.05
    /// Outside a fight, no lead below this distance or above `maximumLeadDistance`.
    public static let minimumLeadDistance: Float = 1
    public static let maximumLeadDistance: Float = 8192
    /// The launch direction that lands a shot of `speed` on `point` under `gravity`
    /// (units per second squared, downwards): the low arc. Out of range, 45 degrees up.
    public static func ballistic(
        from origin: SIMD3<Float>, to point: SIMD3<Float>, speed: Float, gravity: Float
    ) -> SIMD3<Float> {
        let offset = point - origin
        let flat = SIMD2(offset.x, offset.y)
        let distance = simd_length(flat)
        guard gravity > 0, gravity.isFinite, speed > 0, distance > Float.ulpOfOne else {
            return normalizedOrX(offset)
        }
        let speed2 = speed * speed
        let root = speed2 * speed2
            - gravity * (gravity * distance * distance + 2 * offset.z * speed2)
        let pitch = root >= 0
            ? atan((speed2 - root.squareRoot()) / (gravity * distance))
            : Float.pi / 4
        let heading = flat / distance
        return SIMD3(heading.x * cos(pitch), heading.y * cos(pitch), sin(pitch))
    }

    /// The tracker's noise: each axis moves by up to variance × base units.
    public static let aimVariance: Float = 0.9
    public static let aimNoiseBase: Float = 16
    /// The tracker's variance for a spell: 0.5 for fire-and-forget, none for concentration.
    public static func spellAimVariance(concentration: Bool) -> Float {
        concentration ? 0 : 0.5
    }

    /// Seconds a shot of `speed` flies from `origin` to `aim`.
    /// `gravity` bends the path, so the shot is slower over the ground.
    static func flightSeconds(
        from origin: SIMD3<Float>, to aim: SIMD3<Float>, speed: Float, gravity: Float
    ) -> Float {
        let offset = aim - origin
        let flat = simd_length(SIMD2(offset.x, offset.y))
        let launch = ballistic(from: origin, to: aim, speed: speed, gravity: gravity)
        let cosine = simd_length(SIMD2(launch.x, launch.y))
        guard gravity > 0, flat > .ulpOfOne, cosine > .ulpOfOne else {
            return simd_length(offset) / speed
        }
        return flat / (speed * cosine)
    }

    /// How the shot of a fighter leaves and flies.
    public struct Shot: Equatable, Sendable {
        public let speed: Float
        public let gravity: Float
        /// Seconds from the release to the moment the shot leaves.
        public let releaseSeconds: Float

        public init(speed: Float, gravity: Float = 0, releaseSeconds: Float = 0) {
            self.speed = speed
            self.gravity = gravity
            self.releaseSeconds = releaseSeconds
        }
    }

    /// Where a fighter aims so its shot meets a target at `point`. `moved` is how far the
    /// target gets in a number of seconds. The newest flight time is dropped when it is close
    /// enough to the one before, which starts at 0 (docs/skyrim/combat/npc-aim.md#the-aim).
    public static func combatLead(
        from origin: SIMD3<Float>, to point: SIMD3<Float>, shot: Shot,
        moved: (Float) -> SIMD3<Float>
    ) -> SIMD3<Float> {
        guard shot.speed > 0, shot.speed.isFinite else { return point }
        var aim = point
        var flight: Float = 0
        for _ in 0 ..< leadIterations {
            let next = shot.releaseSeconds
                + flightSeconds(from: origin, to: aim, speed: shot.speed, gravity: shot.gravity)
            guard next.isFinite, abs(next - flight) >= leadTolerance else { break }
            flight = next
            aim = point + moved(flight)
        }
        return aim
    }

    /// Where a shooter outside a fight aims at a target that moves with `velocity`. The height
    /// under `gravity` is that of the line the shot starts on.
    public static func plainLead(
        from origin: SIMD3<Float>, to point: SIMD3<Float>,
        velocity: SIMD3<Float>, speed: Float, gravity: Float = 0
    ) -> SIMD3<Float> {
        guard speed > 0, speed.isFinite else { return point }
        var aim = point
        var slope: Float = 0
        for _ in 0 ..< (velocity == .zero ? 1 : leadIterations) {
            let offset = aim - origin
            let flat = simd_length(SIMD2(offset.x, offset.y))
            let distance = gravity > 0 ? flat : simd_length(offset)
            guard
                distance >= minimumLeadDistance, distance <= maximumLeadDistance,
                gravity <= 0 || offset.z <= maximumLeadDistance
            else { break }
            let launch = ballistic(from: origin, to: aim, speed: speed, gravity: gravity)
            slope = launch.z / max(simd_length(SIMD2(launch.x, launch.y)), .ulpOfOne)
            aim = point + velocity
                * flightSeconds(from: origin, to: aim, speed: speed, gravity: gravity)
        }
        guard gravity > 0 else { return aim }
        aim.z = origin.z + slope * simd_length(SIMD2(aim.x - origin.x, aim.y - origin.y))
        return aim
    }

    /// The tracker's noise: a uniform offset of up to ± variance × base on each axis, then a
    /// random share of the variance of the way to another body point. `drifts` holds the ways to
    /// the points it may take, each as likely.
    public static func noisy(
        _ point: SIMD3<Float>, random: inout ConditionRandom,
        variance: Float = aimVariance, base: Float = aimNoiseBase, drifts: [SIMD3<Float>] = []
    ) -> SIMD3<Float> {
        let reach = max(0, variance * base)
        guard reach > 0, reach.isFinite else { return point }
        let moved = point + SIMD3(
            (unit(&random) * 2 - 1) * reach,
            (unit(&random) * 2 - 1) * reach,
            (unit(&random) * 2 - 1) * reach
        )
        guard !drifts.isEmpty else { return moved }
        let drift = drifts[Int(unit(&random) * Float(drifts.count))]
        return moved + drift * (variance * unit(&random))
    }

    /// The largest angle a shot leaves the aim line by, in radians.
    public static func maximumSpread(skill: Float, coneDegrees: Float) -> Float {
        guard skill.isFinite, coneDegrees.isFinite else { return 0 }
        let share = min(max((100 - skill) / 100, 0), 1)
        return max(0, coneDegrees) * Float.pi / 180 * share
    }

    /// `direction` turned by a random angle up to `maximum`: the radius is uniform, not
    /// area-uniform, so shots cluster near the centre. The sine part goes to pitch and the
    /// cosine part to heading.
    public static func spread(
        _ direction: SIMD3<Float>, maximum: Float, random: inout ConditionRandom
    ) -> SIMD3<Float> {
        let forward = normalizedOrX(direction)
        guard maximum > 0, maximum.isFinite else { return forward }
        let radius = unit(&random) * maximum
        let angle = unit(&random) * 2 * Float.pi
        let heading = atan2(forward.y, forward.x) - cos(angle) * radius
        let horizontal = simd_length(SIMD2(forward.x, forward.y))
        let pitch = atan2(forward.z, horizontal) + sin(angle) * radius
        return SIMD3(cos(pitch) * cos(heading), cos(pitch) * sin(heading), sin(pitch))
    }

    /// A value in [0, 1) from the seeded generator.
    static func unit(_ random: inout ConditionRandom) -> Float {
        Float(random.next() >> 40) / Float(1 << 24)
    }

    private static func normalizedOrX(_ direction: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(direction)
        guard length.isFinite, length > Float.ulpOfOne else { return SIMD3(1, 0, 0) }
        return direction / length
    }
}

/// One target's feet at the last two combat steps, so an archer can lead it.
nonisolated struct TargetTrack: Equatable, Sendable {
    private(set) var previous: SIMD3<Float>
    private(set) var current: SIMD3<Float>
    private(set) var step: Double
    private(set) var velocity = SIMD3<Float>.zero

    init(feet: SIMD3<Float>, step: Double) {
        previous = feet
        current = feet
        self.step = step
    }

    /// Takes the feet once per step; a later call in the same step changes nothing.
    mutating func note(_ feet: SIMD3<Float>, step now: Double, seconds: Float) {
        guard now != step else { return }
        previous = current
        current = feet
        step = now
        velocity = seconds > 0 ? (current - previous) / seconds : .zero
    }
}
