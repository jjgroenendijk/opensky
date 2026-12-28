// Melee magnetism: on foot, the player's view slows on the object under the crosshair, and
// can turn with it. Pure; the game session applies the change.
// docs/skyrim/combat/assist.md#melee-magnetism.

public import OpenSkyFormatsESM
import simd

nonisolated public enum MeleeMagnetism {
    /// The three multipliers of the rule, one set for an actor and one for an object.
    public struct Factors: Equatable, Sendable {
        public var strafeHeading: Float
        public var heading: Float
        public var looking: Float

        public init(strafeHeading: Float, heading: Float, looking: Float) {
            self.strafeHeading = strafeHeading
            self.heading = heading
            self.looking = looking
        }

        /// `fMagnetismStrafeHeadingMult`, `fMagnetismHeadingMult`, `fMagnetismLookingMult`.
        /// `Skyrim_Default.ini` sets the first and the last to 0.
        public static let actor = Self(strafeHeading: 0, heading: 1, looking: 0)
        /// The same three settings with `Obj` in the name.
        public static let object = Self(strafeHeading: 0, heading: 0.5, looking: 0.5)
    }

    /// `fMagnetismStrafeBaseSpeed`: both speed terms are divided by this.
    public static let baseSpeed: Float = 350
    /// `fMagnetismStrafeMaxDistance`: the rule fades to nothing at this distance.
    public static let maximumDistance: Float = 750
    /// `fActorDefaultTurningSpeed`, in radians a second: the turning speed without a
    /// movement type.
    public static let defaultTurnSpeed: Float = 2 * .pi
    /// The view's turn, in radians a second, for a look value of 1 to the side.
    public static let lookTurnRate: Float = .pi
    /// A look term of this size or less is skipped.
    public static let leastLookTerm: Float = 0.0001
    /// The view's pitch change, in radians a frame, for a look value of 1 up.
    public static let lookPitch: Float = 0.1

    /// The object under the crosshair, as the world reports it.
    public struct Sighting: Equatable, Sendable {
        /// The actor, or nil for any other object.
        public var actor: ReferenceKey?
        public var position: SIMD3<Float>

        public init(actor: ReferenceKey?, position: SIMD3<Float>) {
            self.actor = actor
            self.position = position
        }
    }

    /// What one frame of the rule reads.
    public struct Frame: Equatable, Sendable {
        /// The player's speed, and the strafe input from -1 (left) to 1 (right).
        public var speed: Float = 0
        public var strafe: Float = 0
        /// The view's heading as a yaw: counter-clockwise, with `cos` on x and `sin` on y.
        public var heading: Float = 0
        /// How far the look input turned the yaw and the pitch this frame, in radians.
        public var look = SIMD2<Float>.zero
        /// The larger rotate-in-place speed of the player's movement type, in radians a second.
        public var turnSpeed = MeleeMagnetism.defaultTurnSpeed
        public var weaponDrawn = false
        public var isRiding = false
        public var targetIsActor = false
        public var distance: Float = 0
        /// The target's travel on the ground plane, in units a second.
        public var targetVelocity = SIMD2<Float>.zero
        public var deltaTime: Float = 0

        /// The factors that apply. Nil takes the stock ones of the target's kind.
        public var changedFactors: Factors?

        public init() {}

        var factors: Factors {
            changedFactors ?? (targetIsActor ? .actor : .object)
        }
    }

    /// The turn of one frame, in radians: `heading` is added to the yaw, `pitch` to the pitch.
    public struct Change: Equatable, Sendable {
        public var heading: Float = 0
        public var pitch: Float = 0

        public static let none = Self()

        public init(heading: Float = 0, pitch: Float = 0) {
            self.heading = heading
            self.pitch = pitch
        }
    }

    /// The rule does nothing while riding, with all inputs at zero, or at an actor while
    /// the weapon is sheathed. A target that is gone or dead gives no frame at all.
    public static func stops(_ frame: Frame) -> Bool {
        if frame.isRiding || frame.deltaTime <= 0 {
            return true
        }
        if frame.strafe == 0, frame.look == .zero {
            return true
        }
        return frame.targetIsActor && !frame.weaponDrawn
    }

    /// The strafe term: the player's speed × the strafe input / 350.
    public static func strafeTerm(_ frame: Frame) -> Float {
        frame.speed * frame.strafe / baseSpeed
    }

    /// The target term, only for a moving actor: the angle between its direction of
    /// travel and the heading, folded into -90 to 90 degrees, × its speed / 350 × -2/π.
    public static func targetTerm(_ frame: Frame) -> Float {
        let speed = simd_length(frame.targetVelocity)
        guard frame.targetIsActor, speed > 0 else { return 0 }
        let travel = atan2(frame.targetVelocity.y, frame.targetVelocity.x)
        var angle = remainder(travel - frame.heading, 2 * Float.pi)
        if angle > .pi / 2 {
            angle = .pi - angle
        } else if angle < -.pi / 2 {
            angle = -.pi - angle
        }
        return angle * speed / baseSpeed * (-2 / .pi)
    }

    /// 1 at the target and 0 at 750 units or more.
    public static func fade(_ frame: Frame) -> Float {
        max(0, 1 - frame.distance / maximumDistance)
    }

    /// What the rule takes off the frame's look turn. It works against the stick, and the
    /// distance does not change it.
    public static func lookTerm(_ frame: Frame) -> SIMD2<Float> {
        guard frame.deltaTime > 0 else { return .zero }
        let value = SIMD2(
            frame.look.x / (lookTurnRate * frame.deltaTime), frame.look.y / lookPitch
        )
        let scaled = value * frame.turnSpeed / .pi
        let factors = frame.factors
        return SIMD2(
            abs(scaled.x) > leastLookTerm ? scaled.x * factors.heading * frame.deltaTime : 0,
            abs(scaled.y) > leastLookTerm
                ? scaled.y * factors.looking * frame.deltaTime * lookPitch : 0
        )
    }

    /// The turn of this frame. The signs are for a yaw: a strafe to the right and a
    /// target that moves to the left both turn the view to the left, toward the target.
    public static func change(_ frame: Frame) -> Change {
        guard !stops(frame) else { return .none }
        let strafing = (strafeTerm(frame) - targetTerm(frame)) * frame.factors.strafeHeading
            * frame.deltaTime * fade(frame)
        let look = lookTerm(frame)
        let change = Change(heading: strafing - look.x, pitch: -look.y)
        return change.heading.isFinite && change.pitch.isFinite ? change : .none
    }
}

/// Runs the rule frame after frame: it reads the target's travel from two sightings and
/// keeps the last turn for `state assist`.
nonisolated public struct MeleeMagnetismTracker: Equatable, Sendable {
    /// The launcher's "Melee magnetism" switch.
    public var isEnabled = true
    /// The target of the last frame that turned the view, and its turn.
    public private(set) var lastTarget: MeleeMagnetism.Sighting?
    public private(set) var lastChange = MeleeMagnetism.Change.none
    /// True when the last frame turned the view.
    public private(set) var isTurning = false
    private var previous: MeleeMagnetism.Sighting?

    public init() {}

    /// The turn of one frame. `frame` carries everything but the target; the distance is
    /// measured from the player's `feet`.
    public mutating func step(
        _ frame: MeleeMagnetism.Frame, sighting: MeleeMagnetism.Sighting?, feet: SIMD3<Float>
    ) -> MeleeMagnetism.Change {
        defer { previous = sighting }
        isTurning = false
        guard isEnabled, let sighting else { return .none }
        var frame = frame
        frame.targetIsActor = sighting.actor != nil
        frame.distance = simd_distance(feet, sighting.position)
        if let previous, previous.actor == sighting.actor, frame.deltaTime > 0 {
            let travel = sighting.position - previous.position
            frame.targetVelocity = SIMD2(travel.x, travel.y) / frame.deltaTime
        }
        let change = MeleeMagnetism.change(frame)
        guard change != .none else { return .none }
        isTurning = true
        lastTarget = sighting
        lastChange = change
        return change
    }
}
