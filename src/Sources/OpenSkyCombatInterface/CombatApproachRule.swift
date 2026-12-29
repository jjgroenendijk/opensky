// How fast a fighter closes in on its target, by distance band. The rule and its sources
// are in docs/skyrim/combat/approach.md.

import Foundation
import simd

/// A speed on the game's scale: 1 is the actor's walk speed, 2 its run speed, and below 1 a
/// share of the walk speed.
nonisolated public struct CombatPace: Equatable, Sendable {
    /// Half of walk, the slowest approach, to run.
    public static let levels: ClosedRange<Float> = 0.5 ... 2

    public static let walk = CombatPace(level: 1)
    public static let fastWalk = CombatPace(level: 1.33)
    public static let jog = CombatPace(level: 1.66)
    public static let run = CombatPace(level: 2)
    public static let sprint = CombatPace(level: 2, sprints: true)

    public let level: Float
    /// The fighter sprints instead of running.
    public let sprints: Bool
    /// The slow band: the fighter loses speed at the harder rate.
    public let brakesHard: Bool

    public init(level: Float, sprints: Bool = false, brakesHard: Bool = false) {
        self.level = level.isFinite
            ? min(max(level, Self.levels.lowerBound), Self.levels.upperBound) : 1
        self.sprints = sprints
        self.brakesHard = brakesHard
    }

    /// True for the half of the scale that plays the run.
    public var runs: Bool {
        level >= 1.5
    }

    /// The share of the way from walk speed to run speed. Below 0 it is the share of the
    /// walk speed that is taken off.
    public var walkRunBlend: Float {
        level - 1
    }
}

/// One fighter's walk and run speed in units a second, which place a speed on the pace scale.
nonisolated public struct CombatWalkRunSpeeds: Equatable, Sendable {
    public var walk: Float
    public var run: Float

    public init(walk: Float, run: Float) {
        self.walk = walk
        self.run = run
    }

    public func scaled(by scale: Float) -> Self {
        Self(walk: walk * scale, run: run * scale)
    }

    /// The speed in units a second at `level`.
    public func speed(at level: Float) -> Float {
        level < 1 ? walk * level : walk + (run - walk) * (level - 1)
    }

    /// Whether an actor of these speeds runs at `speed`: it is at least `share` of the way
    /// from walk to run (docs/skyrim/combat/hit-reactions.md#a-bash).
    public func isRunning(at speed: Float, share: Float) -> Bool {
        speed > 0 && speed >= walk + share * (run - walk)
    }

    /// The level of `speed`, at most run.
    public func level(of speed: Float) -> Float {
        guard walk > 0, speed.isFinite else { return 0 }
        guard speed > walk else { return max(speed, 0) / walk }
        return run > walk ? min(1 + (speed - walk) / (run - walk), 2) : 2
    }
}

/// What the pace of one approach depends on.
nonisolated public struct CombatApproachFacts: Equatable, Sendable {
    public var distance: Float
    public var reach: Float
    /// The advance radii with the fighter's reach added.
    public var radii: CombatAdvanceRadii
    /// From the fighter to its target on the ground plane, of any length.
    public var toTarget: SIMD2<Float>
    public var targetIsStaggered = false
    public var actorVelocity = SIMD2<Float>.zero
    public var targetVelocity = SIMD2<Float>.zero
    /// Nil leaves the target's retreat out of the pace.
    public var speeds: CombatWalkRunSpeeds?

    public init(
        distance: Float, reach: Float, radii: CombatAdvanceRadii, toTarget: SIMD2<Float>
    ) {
        self.distance = distance
        self.reach = reach
        self.radii = radii
        self.toTarget = toTarget
    }

    private var direction: SIMD2<Float> {
        let length = simd_length(toTarget)
        return length > 0 && length.isFinite ? toTarget / length : .zero
    }

    /// The target's speed straight away from the fighter.
    public var retreatSpeed: Float {
        let speed = simd_dot(targetVelocity, direction)
        return speed.isFinite ? max(speed, 0) : 0
    }

    /// The fighter stands, or moves within `degrees` of the direction to the target.
    func movesTowardTarget(within degrees: Float) -> Bool {
        let speed = simd_length(actorVelocity)
        guard speed > 0, speed.isFinite else { return true }
        return simd_dot(actorVelocity / speed, direction) >= cos(degrees * .pi / 180)
    }
}

nonisolated public enum CombatApproachRule {
    /// A target that leaves slower than this, in units a second, counts as standing. Ours.
    public static let movingAwaySpeed: Float = 1

    /// The pace for `facts`: run or sprint beyond the outer radius, fast walk plus the target's
    /// retreat in the middle band, then a blend down to half of the base at the target.
    public static func pace(
        _ facts: CombatApproachFacts, slowdownDistance: Float, settings: CombatAdvanceSettings
    ) -> CombatPace {
        let sprints = maySprint(facts, settings: settings)
        if facts.distance > facts.radii.outer || facts.targetIsStaggered {
            return sprints ? .sprint : .run
        }
        let middle = middleLevel(facts)
        let band = max(slowdownDistance, 0)
        guard facts.distance < facts.radii.inner + band, band > 0 else {
            return CombatPace(level: middle, sprints: sprints && middle >= CombatPace.run.level)
        }
        let base = baseLevel(facts, settings: settings)
        let inner = facts.radii.inner
        let level = if facts.distance >= inner {
            base + (middle - base) * (facts.distance - inner) / band
        } else {
            base / 2 + base / 2 * max(facts.distance, 0) / inner
        }
        return CombatPace(level: level, brakesHard: true)
    }

    /// Beyond the reach plus a stop range a fighter sprints; a target that moves away has a
    /// shorter stop range.
    private static func maySprint(
        _ facts: CombatApproachFacts, settings: CombatAdvanceSettings
    ) -> Bool {
        let stop = facts.retreatSpeed > movingAwaySpeed ? settings.sprintStopMovingRange
            : settings.sprintStopRange
        return facts.distance > facts.reach + stop
    }

    /// Fast walk plus the target's retreat speed, at most run.
    private static func middleLevel(_ facts: CombatApproachFacts) -> Float {
        let fastWalk = CombatPace.fastWalk.level
        guard let speeds = facts.speeds, facts.retreatSpeed > 0 else { return fastWalk }
        return speeds.level(of: speeds.speed(at: fastWalk) + facts.retreatSpeed)
    }

    private static func baseLevel(
        _ facts: CombatApproachFacts, settings: CombatAdvanceSettings
    ) -> Float {
        guard facts.movesTowardTarget(within: settings.slowdownAngleDegrees) else {
            return CombatPace.fastWalk.level
        }
        return max(CombatPace.walk.level, facts.speeds?.level(of: facts.retreatSpeed) ?? 0)
    }
}
