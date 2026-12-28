// Turning one actor in place to face a point. The movement authority
// (`NPCMovementRuntime`) owns an actor's yaw, so a turn is a request to it, like
// a walk. The turn rate is `fActorDefaultTurningSpeed`, or the movement type's combat
// rate for a fighter. The whole actor turns; there is no head tracking or look-at IK.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

/// What starting a turn needs. The placement and scale come from the caller
/// because an actor that has never moved has no entry in the movement runtime
/// at all, and the authored ACHR placement is then the only record of where it
/// is standing.
nonisolated public struct NPCFaceStart: Equatable, Sendable {
    public let actor: ReferenceKey
    public let formID: FormID
    /// Where the actor is standing and how it was authored to be rotated.
    public let placement: PlacedReference.Placement
    public let scale: Float
    /// The world point to turn towards. Only its horizontal bearing is used —
    /// an actor turns about world +Z and never leans.
    public let target: SIMD3<Float>
    /// Radians: the race's angular tolerance. Inside it the actor faces the target.
    public var angularTolerance = NPCFacingHold.settleTolerance
    /// The ground tilt, pitch then roll, apart from the stored angles in `placement`.
    public let tilt: SIMD2<Float>

    public init(
        actor: ReferenceKey,
        formID: FormID,
        placement: PlacedReference.Placement,
        scale: Float,
        tilt: SIMD2<Float> = .zero,
        target: SIMD3<Float>
    ) {
        self.actor = actor
        self.formID = formID
        self.placement = placement
        self.scale = scale
        self.tilt = tilt
        self.target = target
    }

    /// Where the actor is drawn: its heading and tilt, never its stored X and Y.
    public var drawnPlacement: PlacedReference.Placement {
        PlacedReference.Placement(
            position: placement.position, rotation: SIMD3(tilt.x, tilt.y, placement.rotation.z)
        )
    }
}

/// One actor turning on the spot. Deliberately not a `NPCMover` with an empty
/// path: a mover owns a `WalkController`, a path, a stuck timer and a repath
/// budget, none of which mean anything to an actor that is not going anywhere.
nonisolated public struct NPCFacingHold: Equatable, Sendable {
    public let actor: ReferenceKey
    public let formID: FormID
    /// Where the current cell build draws the actor, which the draw delta starts from.
    public internal(set) var authoredPlacement: PlacedReference.Placement
    /// The tilt pitch and roll the actor held when it started; a turn does not change it.
    public let heldTilt: SIMD2<Float>
    /// The stored X and Y angles, which a turn keeps.
    public let storedAngles: SIMD2<Float>
    public let scale: Float
    /// Where the actor stands. Fixed for the life of the hold — this is a turn,
    /// not a move.
    public let feetPosition: SIMD3<Float>
    /// The bearing being turned towards.
    public private(set) var targetYaw: Float
    public private(set) var yaw: Float
    /// How fast the actor turns, in radians per second: `fActorDefaultTurningSpeed`.
    public var turnRate = MovementSpeedSettings.vanilla.defaultTurnRate
    /// A fighter's turn speeds up and slows down with the race's angular acceleration.
    var turnController = AngleController()
    /// Radians: a bearing this close counts as faced, so the actor stops turning.
    public var angularTolerance = Self.settleTolerance

    public init(
        start: NPCFaceStart,
        feetPosition: SIMD3<Float>,
        yaw: Float,
        drawnPlacement: PlacedReference.Placement? = nil
    ) {
        actor = start.actor
        formID = start.formID
        authoredPlacement = drawnPlacement ?? start.drawnPlacement
        heldTilt = start.tilt
        storedAngles = SIMD2(start.placement.rotation.x, start.placement.rotation.y)
        scale = start.scale
        self.feetPosition = feetPosition
        self.yaw = yaw
        targetYaw = Self.bearing(from: feetPosition, to: start.target, fallback: yaw)
        angularTolerance = start.angularTolerance
    }

    /// True once the actor is pointing where it was asked to point, to within
    /// half a degree — below what a viewer can see and above what the fixed
    /// step's own arithmetic settles to.
    var isSettled: Bool {
        abs(NPCYawMath.shortestTurn(from: yaw, to: targetYaw)) <= angularTolerance
    }

    /// Re-aims a hold that is already running, so a player who walks around a
    /// speaker mid-conversation is followed rather than left behind.
    public mutating func aim(at target: SIMD3<Float>) {
        targetYaw = Self.bearing(from: feetPosition, to: target, fallback: targetYaw)
    }

    /// Turns by one frame and reports the drive the animation layer plays.
    ///
    /// The drive is published every frame, settled or not, because a still
    /// actor still has to be told it is still: that is what returns it to its
    /// idle clip after a walk.
    public mutating func advance(
        by frameTime: Float, speeds: ActorMovementSpeeds = ActorMovementSpeeds()
    ) -> NPCLocomotionDriveUpdate {
        if isSettled {
            turnController = AngleController()
        } else if speeds.isFighting, let type = speeds.speeds, type.rotateInPlaceRun > 0 {
            turnInCombat(by: frameTime, type: type, ramp: speeds.ramp)
        } else {
            yaw = NPCYawMath.turn(
                from: yaw,
                to: targetYaw,
                maximum: turnRate * max(frameTime, 0)
            )
        }
        return NPCLocomotionDriveUpdate(
            actor: actor,
            intent: .still,
            gait: .walk
        )
    }

    private mutating func turnInCombat(
        by frameTime: Float, type: MovementType.Speeds, ramp: MovementRamp?
    ) {
        let error = NPCYawMath.shortestTurn(from: yaw, to: targetYaw)
        guard let ramp else {
            let limit = type.combatTurnRate * max(frameTime, 0)
            yaw += min(max(error, -limit), limit)
            return
        }
        yaw += turnController.step(
            error: error, maximumRate: type.combatTurnRate,
            acceleration: AngleController.acceleration(
                rate: turnController.rate, turnRate: type.rotateInPlaceRun,
                time: ramp.angularAccelerationTime
            ),
            deltaTime: frameTime
        )
    }

    public var transform: ReferenceTransformOverride {
        ReferenceTransformOverride(
            position: feetPosition,
            rotation: SIMD3(
                storedAngles.x, storedAngles.y,
                NPCYawMath.heading(fromYaw: yaw)
            ),
            scale: scale, tilt: heldTilt
        )
    }

    /// The same projection `NPCMover` publishes, so a turning actor and a
    /// walking one reach the draw path identically.
    public var instanceDelta: float4x4 {
        NPCDrawDelta.from(drawn: authoredPlacement, to: transform, scale: scale)
    }

    public var readout: NPCMovementReadout {
        NPCMovementReadout(
            actor: actor,
            state: isSettled ? .facing : .turning,
            feetPosition: feetPosition,
            yaw: yaw,
            waypointIndex: 0,
            waypointCount: 0,
            gait: .walk,
            repathCount: 0
        )
    }

    public func persistence(reason: NPCMovementSettleReason) -> NPCMovementPersistence {
        NPCMovementPersistence(actor: actor, transform: transform, cell: nil, reason: reason)
    }

    /// The tolerance of an actor with no race.
    public static let settleTolerance = MatrixMath.radians(fromDegrees: 0.5)

    /// The yaw that points from `origin` at `target`, or `fallback` when the
    /// two are the same column of air.
    public static func bearing(
        from origin: SIMD3<Float>,
        to target: SIMD3<Float>,
        fallback: Float
    ) -> Float {
        let delta = SIMD2(target.x - origin.x, target.y - origin.y)
        guard simd_length(delta) > .ulpOfOne else { return fallback }
        return atan2f(delta.y, delta.x)
    }
}

/// The bounded-turn arithmetic a mover corners with and a facing hold turns
/// with. One home, because two copies of an angle wrap is how a walking actor
/// and a turning one end up disagreeing about which way round is shorter.
nonisolated public enum NPCYawMath: Sendable {
    /// The signed turn from one bearing to another, taking the short way round.
    public static func shortestTurn(from source: Float, to target: Float) -> Float {
        var delta = (target - source).truncatingRemainder(dividingBy: .pi * 2)
        if delta > .pi {
            delta -= .pi * 2
        }
        if delta < -.pi {
            delta += .pi * 2
        }
        return delta
    }

    /// The walk yaw, counter-clockwise from +X, of a placement's `angleZ`, which is
    /// clockwise from north (docs/skyrim/camera/player-camera.md).
    public static func yaw(fromHeading heading: Float) -> Float {
        .pi / 2 - heading
    }

    /// The `angleZ` that faces a placement along walk yaw `yaw`.
    public static func heading(fromYaw yaw: Float) -> Float {
        .pi / 2 - yaw
    }

    /// The same turn, clamped to what one step is allowed to rotate by.
    public static func turn(from source: Float, to target: Float, maximum: Float) -> Float {
        let delta = shortestTurn(from: source, to: target)
        return source + min(max(delta, -maximum), maximum)
    }
}
