// One actor's breath under water, when an NPC swims up for air, and when an actor gasps as it
// comes up. See docs/engine/walk-mode.md#other-water-reactions.

import Foundation

/// What one frame in or out of the water means for an actor.
nonisolated public struct ActorWaterStep: Equatable, Sendable {
    /// At least `SwimRule.headUnderSubmersion` of the body is under the surface.
    public var isUnderWater: Bool
    /// Water breathing, god mode, or a race that breathes out of water keeps the breath full.
    public var keepsBreath: Bool
    /// Water height minus foot height, in game units.
    public var depth: Float
    /// Forward swim speed in units per second, scale and speed multiplier included.
    public var swimSpeed: Float
    /// Whether this actor may start to swim up: an NPC whose race also walks or flies.
    public var mayStartSurfacing: Bool
    public var seconds: Float

    public init(
        isUnderWater: Bool, keepsBreath: Bool, depth: Float, swimSpeed: Float,
        mayStartSurfacing: Bool, seconds: Float
    ) {
        self.isUnderWater = isUnderWater
        self.keepsBreath = keepsBreath
        self.depth = depth
        self.swimSpeed = swimSpeed
        self.mayStartSurfacing = mayStartSurfacing
        self.seconds = seconds
    }
}

/// What the step asks of the world.
nonisolated public struct ActorWaterReaction: Equatable, Sendable {
    public var startsSurfacing = false
    public var endsSurfacing = false
    /// The actor says its `LWBS` leave-water-breath line.
    public var gasps = false

    public init() {}
}

/// An actor's breath and the two timers the water reactions read.
nonisolated public struct ActorWaterBreath: Equatable, Sendable {
    /// Seconds of one unbroken stay under water before coming up says the gasp.
    public static let gaspSeconds: Float = 4
    /// The swim-up goal is this far above the surface, with this radius.
    public static let surfaceLift: Float = 25
    public static let surfaceRadius: Float = 25

    public let fullSeconds: Float
    public private(set) var remainingSeconds: Float
    /// Seconds of the current stay under water.
    public private(set) var underWaterSeconds: Float = 0
    public private(set) var isSurfacing = false

    public init(fullSeconds: Float) {
        self.fullSeconds = fullSeconds
        remainingSeconds = fullSeconds
    }

    /// The swim-up test: breath after this frame below 1.5 x depth / speed + 1 seconds.
    /// Example: 300 units deep at 120 units a second gives 4.75 s.
    public static func surfacingThreshold(depth: Float, swimSpeed: Float) -> Float {
        guard swimSpeed > 0, swimSpeed.isFinite, depth.isFinite else { return 1 }
        return 1.5 * max(depth, 0) / swimSpeed + 1
    }

    public mutating func advance(_ step: ActorWaterStep) -> ActorWaterReaction {
        var reaction = ActorWaterReaction()
        let seconds = step.seconds.isFinite ? max(step.seconds, 0) : 0
        if step.isUnderWater {
            underWaterSeconds += seconds
        } else {
            reaction.gasps = underWaterSeconds >= Self.gaspSeconds
            underWaterSeconds = 0
        }
        guard step.isUnderWater, !step.keepsBreath else {
            remainingSeconds = fullSeconds
            if isSurfacing {
                isSurfacing = false
                reaction.endsSurfacing = true
            }
            return reaction
        }
        let after = min(remainingSeconds - seconds, fullSeconds)
        if
            step.mayStartSurfacing, !isSurfacing, seconds > 0, after >= 0,
            after < Self.surfacingThreshold(depth: step.depth, swimSpeed: step.swimSpeed)
        {
            isSurfacing = true
            reaction.startsSurfacing = true
        }
        remainingSeconds = max(after, 0)
        return reaction
    }
}
