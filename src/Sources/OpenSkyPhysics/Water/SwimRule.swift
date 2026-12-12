// When a character swims, where it floats, and when it leaves the water. The same rule
// holds for the player and every NPC. See docs/engine/ground-and-water-contact.md#water.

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
    /// A resting swimmer sinks just past the swim submersion; a jump within this much of it
    /// still counts as at the surface (docs/engine/unverified-values.md).
    public static let surfaceJumpTolerance: Float = 0.01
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
    public static func swims(_ contact: SwimContact) -> Bool {
        guard contact.wasSwimming else {
            return !contact.isRising && contact.submersion >= swimSubmersion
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

    /// Whether a jump now ends swimming: only at the surface.
    public static func canJumpOut(submersion: Float) -> Bool {
        submersion < swimSubmersion + surfaceJumpTolerance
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

/// What the swim rule reads for one step.
nonisolated public struct SwimContact: Equatable, Sendable {
    public var submersion: Float
    public var wasSwimming: Bool
    /// Walkable ground was found by the ground search below the feet.
    public var hasGroundBelow: Bool
    public var isRising: Bool

    public init(submersion: Float, wasSwimming: Bool, hasGroundBelow: Bool, isRising: Bool) {
        self.submersion = submersion
        self.wasSwimming = wasSwimming
        self.hasGroundBelow = hasGroundBelow
        self.isRising = isRising
    }
}
