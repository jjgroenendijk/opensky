// When a character swims, where it floats, and when it leaves the water. The same rule
// holds for the player and every NPC. See docs/skyrim/physics/ground-and-water-contact.md#water.

import Foundation

nonisolated public enum SwimRule {
    /// Submersion at which swimming starts, and under which it may stop.
    public static let swimSubmersion: Float = 0.7
    /// Submersion at which a character counts as in water.
    public static let inWaterSubmersion: Float = 0.01
    /// Submersion at which the head is under water and the breath timer runs.
    public static let headUnderSubmersion: Float = 0.875
    /// A jump out of the water reaches this many times the normal jump height.
    public static let surfaceJumpHeightScale: Float = 2
    /// A pitch this small, in radians, leaves the swim input level.
    public static let levelPitch: Float = 0.0001

    /// How deep the feet are, as a fraction of the body height, from 0 to 1.
    /// Example: feet 96 units under the surface of a 128-unit body give 0.75.
    public static func submersion(surface: Float, feetHeight: Float, bodyHeight: Float) -> Float {
        guard surface.isFinite, bodyHeight > 0, surface > feetHeight else { return 0 }
        return min((surface - feetHeight) / bodyHeight, 1)
    }

    /// Whether the character swims in this step.
    /// Depth alone starts swimming; only shallow water with ground below ends it.
    /// A character that rises, such as after a jump out of the water, does not start.
    /// The water carries a water walker in any depth, whatever the ground below.
    public static func swims(_ contact: SwimContact, body: SwimBody = .normal) -> Bool {
        if body == .waterWalker {
            return contact.submersion >= inWaterSubmersion
                && (contact.wasSwimming || contact.riseSpeed <= waterWalkerRiseSpeed)
        }
        guard contact.wasSwimming else {
            return contact.riseSpeed <= 0 && contact.submersion >= swimSubmersion
        }
        if contact.hasGroundBelow {
            return contact.submersion >= swimSubmersion
        }
        return contact.submersion >= inWaterSubmersion
    }

    /// The feet height at which a still swimmer rests: at the swim submersion.
    /// Example: a 128-unit body rests with its feet 89.6 units under the surface.
    public static func restingFeetHeight(surface: Float, bodyHeight: Float) -> Float {
        surface - swimSubmersion * bodyHeight
    }

    /// At the surface, under the swim submersion, a swimmer cannot rise and gravity pulls it
    /// down. Under water it moves at the wanted speed, with no gravity and no buoyancy.
    public static func verticalVelocity(
        wanted: Float, submersion: Float, gravityStep: Float
    ) -> Float {
        guard submersion < swimSubmersion else { return wanted }
        return min(wanted, 0) - gravityStep
    }

    /// Whether a jump now ends swimming: only at the surface. `depth` is how far the feet
    /// are under it.
    public static func canJumpOut(submersion: Float, depth: Float, body: SwimBody) -> Bool {
        body == .waterWalker ? depth < waterWalkerJumpDepth : submersion < swimSubmersion
    }

    /// Whether the body swims or walks: a water walker walks until it is as deep as a
    /// swimmer, though the water carries it from `inWaterSubmersion` on.
    public static func playsSwim(submersion: Float, body: SwimBody) -> Bool {
        body != .waterWalker || submersion >= swimSubmersion
    }

    /// Gravity pushes a water walker up while its feet are deeper than this.
    public static let waterWalkerDepth: Float = 10
    /// A water walker's feet count as at the surface for a jump while less deep than this.
    public static let waterWalkerJumpDepth: Float = 350
    /// The water does not catch a water walker that rises faster than this.
    public static let waterWalkerRiseSpeed: Float = 70

    /// One step of gravity pushes a water walker up below its rest depth. Above it nothing
    /// acts, so it keeps its depth.
    public static func waterWalkerVelocity(
        wanted: Float, depth: Float, gravityStep: Float
    ) -> Float {
        depth > waterWalkerDepth ? wanted + gravityStep : wanted
    }

    /// The vertical speed a swimmer asks for, after its body's rule: a horse never moves
    /// down, so it cannot dive below the swim submersion.
    public static func wantedVertical(_ wanted: Float, body: SwimBody) -> Float {
        body == .holdsDepth ? max(wanted, 0) : wanted
    }

    /// The forward speed turned about the sideways axis by the look pitch, positive up:
    /// what stays forward, as a share, and the vertical speed. Example: 80.1 units per
    /// second at 30 degrees down gives a share of 0.866 and -40.05.
    public static func pitched(
        forwardSpeed: Float,
        pitch: Float
    ) -> (share: Float, vertical: Float) {
        guard abs(pitch) > levelPitch else { return (1, 0) }
        return (cosf(pitch), forwardSpeed * sinf(pitch))
    }
}

/// How an actor's body meets water, beyond the swim rule.
nonisolated public enum SwimBody: Equatable, Sendable {
    case normal
    /// `WaterWalking` is not 0: the water carries the actor, which walks on it.
    case waterWalker
    /// The horse keyword: a swimmer's downward speed is set to 0.
    case holdsDepth
}

/// What the swim rule reads for one step.
nonisolated public struct SwimContact: Equatable, Sendable {
    public var submersion: Float
    public var wasSwimming: Bool
    /// Walkable ground was found by the ground search below the feet.
    public var hasGroundBelow: Bool
    /// Vertical speed, units per second, positive up.
    public var riseSpeed: Float

    public init(submersion: Float, wasSwimming: Bool, hasGroundBelow: Bool, riseSpeed: Float) {
        self.submersion = submersion
        self.wasSwimming = wasSwimming
        self.hasGroundBelow = hasGroundBelow
        self.riseSpeed = riseSpeed
    }
}
