// The pure rules of riding: who the player may mount, how a mount steers, and what a
// rider may not do. `MountCoordinator` is the shell. See docs/skyrim/world/riding.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

/// Who owns a mount, as the crime rules see it.
nonisolated public enum MountOwnership: Equatable, Sendable {
    /// No owner, or the player.
    case free
    /// Somebody else: riding it is a crime.
    case other
}

/// What the world says about one actor the player wants to mount.
nonisolated public struct MountCandidate: Equatable, Sendable {
    public var isDead = false
    /// `ActorTypeHorse` on the race or the actor: a mount without a perk.
    public var hasHorseKeyword = false
    /// The rider drives it: a horse, or a race with flags 2 `0x8`. Otherwise a dragon
    /// runs its own flight.
    public var riderDrives = false
    public var isKnockedDown = false
    /// From the rider to the mount, in units.
    public var distance: Float = 0
    /// The saddle bone the skeleton has, or nil when it has none.
    public var saddleBone: String?
    /// The race carries `ActorTypeDragon`.
    public var isDragon = false
    /// The result of the player's Allow Mount Actor entry points with this actor as
    /// the target, starting from 0.
    public var allowMountActor: Float = 0
    /// Another actor already sits on it.
    public var isRidden = false
    public var ownership = MountOwnership.free

    public var kind: MountKind {
        isDragon && !riderDrives ? .dragon : .horse
    }

    public init() {}
}

nonisolated public enum MountDecision: Equatable, Sendable {
    /// Mount it. `steals` is true when riding it is a crime.
    case mount(MountKind, saddleBone: String, steals: Bool)
    case refuse(MountRefusal)
}

/// How far a mount turns and how much it moves forward in one step.
nonisolated public struct MountSteer: Equatable, Sendable {
    /// Walk yaw, counter-clockwise from +X.
    public var heading: Float
    /// 0 stands still, 1 is full forward input.
    public var throttle: Float
}

nonisolated public enum MountRules: Sendable {
    /// How long a mount may wait for its end event before it completes anyway.
    public static let phaseTimeout: Float = 8
    /// How long a dismount clip may run without its exit event, and how long the clip may
    /// take to start (docs/skyrim/world/riding.md#time-limits).
    static let dismountTimeout: Float = 15
    static let dismountStartTimeout: Float = 3

    /// The furthest a rider may stand from the mount it mounts.
    public static let maximumMountDistance: Float = 3000

    /// `ActorTypeHorse` makes a mount; any other actor needs Allow Mount Actor to pass.
    public static func decide(_ candidate: MountCandidate?, isRiding: Bool) -> MountDecision {
        guard !isRiding else { return .refuse(.alreadyRiding) }
        guard let candidate else { return .refuse(.notLoaded) }
        guard !candidate.isDead else { return .refuse(.dead) }
        guard !candidate.isKnockedDown else { return .refuse(.knockedDown) }
        guard !candidate.isRidden else { return .refuse(.ridden) }
        guard candidate.distance <= maximumMountDistance else { return .refuse(.tooFar) }
        let kind = candidate.kind
        if !candidate.hasHorseKeyword, candidate.allowMountActor == 0 {
            return .refuse(candidate.isDragon ? .needsPerk : .notMount)
        }
        guard let saddle = candidate.saddleBone else { return .refuse(.noSaddle) }
        return .mount(
            kind, saddleBone: saddle, steals: kind == .horse && candidate.ownership == .other
        )
    }

    /// What bounds a ridden mount's turn.
    public struct TurnLimits: Equatable, Sendable {
        /// Radians a second.
        public var maximumRate: Float
        /// The race's angular acceleration time, in seconds.
        public var accelerationTime: Float

        public init(maximumRate: Float, accelerationTime: Float) {
            self.maximumRate = maximumRate
            self.accelerationTime = accelerationTime
        }
    }

    /// A ridden mount's turn: its controller and what bounds it.
    public struct MountTurn: Equatable, Sendable {
        public var controller: AngleController
        public var limits: TurnLimits
        /// The frame's step, in seconds.
        public var deltaTime: Float

        public init(
            controller: AngleController = AngleController(), limits: TurnLimits,
            deltaTime: Float = 0
        ) {
            self.controller = controller
            self.limits = limits
            self.deltaTime = deltaTime
        }
    }

    /// How long a ridden mount takes to go from a stand to its full gait, or back.
    public static let speedRampTime: Float = 1

    /// Turns `heading` toward the direction the player pushes, seen from the camera, with
    /// the race's angle controller. A ridden mount cannot back up: pushing back turns it
    /// around while it moves.
    public static func steer(
        heading: Float, push: (forward: Float, right: Float), cameraYaw: Float,
        turn: inout MountTurn
    ) -> MountSteer {
        let deltaTime = turn.deltaTime
        let (forward, right) = push
        let amount = min(simd_length(SIMD2(forward, right)), 1)
        let error = wantedTurn(
            heading: heading, forward: forward, right: right, cameraYaw: cameraYaw
        ) ?? 0
        let acceleration = AngleController.acceleration(
            rate: turn.controller.rate, turnRate: turn.limits.maximumRate,
            time: turn.limits.accelerationTime
        )
        let change = turn.controller.step(
            error: error, maximumRate: turn.limits.maximumRate, acceleration: acceleration,
            deltaTime: deltaTime
        )
        guard deltaTime > 0, amount > 0.001 || change != 0 else {
            return MountSteer(heading: heading, throttle: 0)
        }
        return MountSteer(heading: remainder(heading + change, 2 * Float.pi), throttle: amount)
    }

    /// The widest the camera's yaw may stray from a moving horse's heading.
    public static let cameraDragAngle: Float = .pi / 2

    /// A rider's camera keeps its world yaw; while the horse moves, the horse drags it
    /// along once it is more than `cameraDragAngle` away.
    public static func dragCamera(yaw: Float, heading: Float, mountSpeed: Float) -> Float {
        guard mountSpeed > 0.5 else { return yaw }
        let offset = remainder(yaw - heading, 2 * Float.pi)
        let held = min(max(offset, -cameraDragAngle), cameraDragAngle)
        return remainder(heading + held, 2 * Float.pi)
    }

    /// Moves the asked speed share toward `target` at one full gait per
    /// `speedRampTime`, so a start or a stop takes a second.
    public static func rampThrottle(_ current: Float, toward target: Float, deltaTime: Float)
        -> Float
    {
        guard deltaTime > 0 else { return current }
        let step = deltaTime / speedRampTime
        return current + min(max(target - current, -step), step)
    }

    /// The signed angle, in radians, from `heading` to the direction the player pushes.
    /// Nil while the player pushes no direction.
    public static func wantedTurn(
        heading: Float, forward: Float, right: Float, cameraYaw: Float
    ) -> Float? {
        guard simd_length(SIMD2(forward, right)) > 0.001 else { return nil }
        let ahead = SIMD2(cos(cameraYaw), sin(cameraYaw))
        let side = SIMD2(sin(cameraYaw), -cos(cameraYaw))
        let wanted = ahead * forward + side * right
        return remainder(atan2(wanted.y, wanted.x) - heading, 2 * Float.pi)
    }

    /// The input a rider keeps. On horseback the game allows melee weapons, bows, and
    /// crossbows in the right hand, and blocks sneaking, blocking, magic, shouts,
    /// unarmed attacks, and staves (UESP "Skyrim:Combat", Horse-Mounted Combat). A dragon
    /// rider shouts and casts readied spells (UESP "Skyrim:Dragon Riding"). Jump and
    /// sneak go to the mount.
    public static func riderInput(
        _ input: CameraInput, rightHandType: Int32, kind: MountKind = .horse
    ) -> CameraInput {
        var kept = input
        kept.sneak = false
        kept.block = false
        kept.jump = false
        kept.shout = kind == .dragon && input.shout
        let attacks = kind == .dragon
            ? rightHandType == readiedSpell : isMountedWeapon(rightHandType)
        if !attacks {
            kept.attack = false
            kept.attackHeld = false
        }
        return kept
    }

    /// `iRightHandType` of a readied spell, the one thing a dragon rider casts by hand.
    public static let readiedSpell: Int32 = 9

    /// The place that must be free before the player gets off: `offset` in the mount's own
    /// frame, x to its right, y forward, z up, turned by its heading, pitch, and roll.
    static func dismountPlace(
        offset: SIMD3<Float>, feet: SIMD3<Float>, yaw: Float, tilt: GroundTilt
    ) -> SIMD3<Float> {
        let root = MatrixMath.actorPlacement(
            position: feet, rotation: SIMD3(tilt.pitch, tilt.roll, .pi / 2 - yaw), scale: 1
        )
        let place = root * SIMD4(offset, 1)
        return SIMD3(place.x, place.y, place.z)
    }

    /// The mount offset of `HorseRace`, for a mount whose race is not known.
    public static let horseMountOffset = SIMD3<Float>(-63.479, 0, 0)
    /// A rider gets on turned this far to the right of the mount's heading, in radians.
    public static let boardingTurn: Float = .pi / 2

    /// Where a rider stands to get on: `offset` in the frame of the mount at `feet`.
    public static func boardingPlace(
        offset: SIMD3<Float>, feet: SIMD3<Float>, rotation: SIMD3<Float>
    ) -> SIMD3<Float> {
        let place = MatrixMath.actorPlacement(position: feet, rotation: rotation, scale: 1)
            * SIMD4(offset, 1)
        return SIMD3(place.x, place.y, place.z)
    }

    /// One-handed and two-handed melee weapons, bows, and crossbows, in the
    /// `iRightHandType` encoding (docs/skyrim/combat/graph-names.md).
    public static func isMountedWeapon(_ rightHandType: Int32) -> Bool {
        (1 ... 7).contains(rightHandType) || rightHandType == 12
    }
}

nonisolated extension MountKind {
    public var events: MountGraphEvents {
        self == .horse ? .horse : .dragon
    }
}
