// When a Shout package's actor faces its target well enough to shout.
// See docs/skyrim/magic/shouts.md#an-npc-shout.

public import OpenSkyGameData
import simd

/// The shouter's body, as the facing test reads it.
nonisolated public struct ShoutStance: Equatable, Sendable {
    public let feet: SIMD3<Float>
    public let yaw: Float
    public let height: Float
    public let isFlying: Bool
    /// The `Weapon` node, when a bow, crossbow, or staff is in the right hand; the feet
    /// without that node. Nil with any other hand.
    public let aimedWeapon: SIMD3<Float>?

    public init(
        feet: SIMD3<Float>, yaw: Float, height: Float, isFlying: Bool,
        aimedWeapon: SIMD3<Float>?
    ) {
        self.feet = feet
        self.yaw = yaw
        self.height = height
        self.isFlying = isFlying
        self.aimedWeapon = aimedWeapon
    }

    /// The pitch the package gives the body toward `aim`, up to straight up or down. A flying
    /// body stays level.
    public func pitch(toward aim: SIMD3<Float>) -> Float {
        guard !isFlying else { return 0 }
        return ShoutPackageAim.elevation(
            from: feet + SIMD3(0, 0, height * ShoutPackageAim.pitchHeightShare), to: aim
        )
    }
}

/// Whom a Shout package aims at.
nonisolated public struct ShoutTarget: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let aim: SIMD3<Float>
    public let isDeadActor: Bool

    public init(position: SIMD3<Float>, aim: SIMD3<Float>, isDeadActor: Bool) {
        self.position = position
        self.aim = aim
        self.isDeadActor = isDeadActor
    }
}

nonisolated public enum ShoutPackageAim {
    /// `fAIShoutToleranceDegrees`; each angle may be off by half of it.
    public static let vanillaToleranceDegrees: Float = 5
    /// The yaw limits without an aimed weapon, for any target and for a dead actor.
    static let unaimedRadians: Float = 35 * .pi / 180
    static let deadTargetRadians: Float = 70 * .pi / 180
    /// The turn a Shout package asks for ends within this.
    public static let turnToleranceDegrees: Float = 1
    /// The height the body's pitch is measured from, as a share of its own.
    static let pitchHeightShare: Float = 0.75

    public static func toleranceDegrees(store: GameSettingStore) -> Float {
        var degrees = vanillaToleranceDegrees
        store.read("fAIShoutToleranceDegrees", into: &degrees, \.self)
        return degrees
    }

    /// How often a procedure that waits looks again: for its shout, its target, its facing,
    /// a free line, or the end of its cast.
    public static let checkSeconds: Float = 0.1

    /// The cone around the shouter's body heading in which a nearer actor blocks.
    public static let blockRadians: Float = 10 * .pi / 180

    /// Hold When Blocked: another actor nearer than the target, by 3D distance, whose
    /// yaw is within 10° of the shouter's body heading. The caller leaves out the shouter,
    /// the target, and disabled, dead, or downed actors.
    public static func isBlocked(
        shouter: (feet: SIMD3<Float>, yaw: Float), target: SIMD3<Float>,
        others: [SIMD3<Float>]
    ) -> Bool {
        let reach = simd_distance(shouter.feet, target)
        return others.contains { other in
            simd_distance(shouter.feet, other) < reach
                && facingError(yaw: shouter.yaw, from: shouter.feet, to: other) <= blockRadians
        }
    }

    /// Whether the body faces the target well enough to shout.
    public static func faces(
        _ stance: ShoutStance, target: ShoutTarget,
        toleranceDegrees: Float = vanillaToleranceDegrees
    ) -> Bool {
        guard let weapon = stance.aimedWeapon else {
            let limit = target.isDeadActor ? deadTargetRadians : unaimedRadians
            return facingError(yaw: stance.yaw, from: stance.feet, to: target.position) <= limit
        }
        let limit = toleranceDegrees / 2 * .pi / 180
        let pitchError = elevation(from: weapon, to: target.aim) - stance.pitch(toward: target.aim)
        return facingError(yaw: stance.yaw, from: weapon, to: target.aim) <= limit
            && abs(pitchError) <= limit
    }

    /// The angle above the horizon from `origin` to `point`.
    static func elevation(from origin: SIMD3<Float>, to point: SIMD3<Float>) -> Float {
        let offset = point - origin
        guard simd_length(offset) > 0.001 else { return 0 }
        return atan2(offset.z, simd_length(SIMD2(offset.x, offset.y)))
    }

    /// The turn, in radians from 0 to pi, between a yaw and the bearing to `point`.
    public static func facingError(
        yaw: Float,
        from origin: SIMD3<Float>,
        to point: SIMD3<Float>
    ) -> Float {
        let offset = SIMD2(point.x - origin.x, point.y - origin.y)
        guard simd_length(offset) > 0.001 else { return 0 }
        return abs(remainder(atan2(offset.y, offset.x) - yaw, 2 * .pi))
    }
}
