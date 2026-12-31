// Turning one actor in place to face a point. The movement authority
// (`NPCMovementRuntime`) owns an actor's yaw, so a turn is a request to it, like
// a walk. The whole actor turns; there is no head tracking or look-at IK.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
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
    /// Radians: inside it the actor faces the target.
    public var angularTolerance = NPCFacingHold.settleTolerance
    public var pace = NPCTurnPace.plain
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

/// One actor turning on the spot: with an animation of the Path End list when one passes, and
/// else at the rate of its movement type (docs/skyrim/ai/path-animations.md#turns-on-the-spot).
nonisolated public struct NPCFacingHold: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// The turn is over, or none was needed.
        case settled
        /// The Path End list is still to be read, or its motion loads.
        case unchecked
        case loading(NPCPathClip)
        case playing(ClipMotion)
        case steering
        /// Inside the allowed error the heading is dropped and the turn rate runs out.
        case runningOut
    }

    public let actor: ReferenceKey
    public let formID: FormID
    /// Where the current cell build draws the actor, which the draw delta starts from.
    public internal(set) var authoredPlacement: PlacedReference.Placement
    /// The tilt pitch and roll the actor held when it started; a turn does not change it.
    public let heldTilt: SIMD2<Float>
    /// The stored X and Y angles, which a turn keeps.
    public let storedAngles: SIMD2<Float>
    public let scale: Float
    /// Where the actor stands. Only a clip that travels moves it.
    public internal(set) var feetPosition: SIMD3<Float>
    /// The bearing being turned towards.
    public private(set) var targetYaw: Float
    public private(set) var yaw: Float
    /// The rate of an actor without a movement type, in radians per second:
    /// `fActorDefaultTurningSpeed`.
    public var turnRate = MovementSpeedSettings.vanilla.defaultTurnRate
    var turnController = AngleController()
    /// Radians: a bearing this close counts as faced.
    public private(set) var angularTolerance = Self.settleTolerance
    private(set) var pace = NPCTurnPace.plain
    private(set) var phase = Phase.unchecked
    /// The turn chosen on the way here, for the goal facing.
    var pathEnd: NPCPathEndTurn?
    /// This frame's step of the clip that turns the actor.
    private(set) var clipStep = SIMD2<Float>.zero
    /// The outcome of the last Path End check, for the state read.
    private(set) var check: String?
    /// How the actor rested when its walk or turn ended with a turn rate left; the hold then
    /// only lets that rate run out.
    private(set) var rest: NPCMovementReadout?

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
        pace = start.pace
        phase = isFaced ? .settled : .unchecked
    }

    /// Lets the turn rate of an actor run out that stopped where `parked` says.
    init(coasting parked: NPCParkedMovement, controller: AngleController) {
        actor = parked.readout.actor
        formID = parked.formID
        authoredPlacement = parked.drawnPlacement
        heldTilt = parked.transform.tilt
        let angles = parked.transform.rotation
        storedAngles = SIMD2(angles.x, angles.y)
        scale = parked.scale
        feetPosition = parked.readout.feetPosition
        yaw = parked.readout.yaw
        targetYaw = yaw
        turnController = controller
        phase = .runningOut
        rest = parked.readout
    }

    /// The turn is over and its rate has run out.
    var isSettled: Bool {
        phase == .settled
    }

    /// The actor no longer turns to its heading, though its rate may still run out.
    var isDone: Bool {
        phase == .settled || phase == .runningOut
    }

    var isCoasting: Bool {
        rest != nil
    }

    var usesClipSet: Bool {
        if case .clip = pathEnd?.choice { return true }
        return switch phase {
        case .loading, .playing: true
        case .settled, .unchecked, .steering, .runningOut: false
        }
    }

    private var error: Float {
        NPCYawMath.shortestTurn(from: yaw, to: targetYaw)
    }

    private var isFaced: Bool {
        abs(error) <= angularTolerance
    }

    /// Whether the hold turns, or has turned, to `yaw`.
    func isAimed(at yaw: Float) -> Bool {
        !isCoasting
            && abs(NPCYawMath.shortestTurn(from: targetYaw, to: yaw)) <= Self.settleTolerance
    }

    /// Re-aims a hold that is already running, so a player who walks around a speaker is
    /// followed. A turn that is over starts again only for another heading, past the allowed
    /// error. An animation first plays to its end.
    public mutating func aim(_ start: NPCFaceStart) {
        let yaw = Self.bearing(from: feetPosition, to: start.target, fallback: targetYaw)
        switch phase {
        case .loading, .playing: return
        case .unchecked, .steering: break
        case .settled, .runningOut:
            let off = abs(NPCYawMath.shortestTurn(from: self.yaw, to: yaw))
            guard !isAimed(at: yaw), off > start.angularTolerance else { return }
            phase = .unchecked
        }
        rest = nil
        targetYaw = yaw
        angularTolerance = start.angularTolerance
        pace = start.pace
    }

    /// Ends the turn; the rate that is left runs out. False when there is none to run out.
    mutating func letGo() -> Bool {
        guard !isCoasting, phase == .steering || phase == .runningOut, hasRate else {
            return false
        }
        var rest = readout
        rest.state = .halted
        self.rest = rest
        phase = .runningOut
        return true
    }

    private var hasRate: Bool {
        abs(turnController.rate) >= AngleController.deadZone
    }

    /// Root motion moves and turns the actor, and the heading it wants with it.
    mutating func shift(by displacement: SIMD2<Float>, turning turn: Float) {
        feetPosition += SIMD3(displacement.x, displacement.y, 0)
        yaw += turn
        targetYaw += turn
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
        if var rest {
            (rest.feetPosition, rest.yaw) = (feetPosition, yaw)
            return rest
        }
        var readout = NPCMovementReadout(
            actor: actor,
            state: isSettled ? .facing : .turning,
            feetPosition: feetPosition,
            yaw: yaw,
            waypointIndex: 0,
            waypointCount: 0,
            gait: .walk,
            repathCount: 0
        )
        readout.endMove = check
        return readout
    }

    public func persistence(reason: NPCMovementSettleReason) -> NPCMovementPersistence {
        NPCMovementPersistence(actor: actor, transform: transform, cell: nil, reason: reason)
    }

    /// The tolerance of a turn that names none.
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

nonisolated extension NPCFacingHold {
    /// Turns by one frame.
    @MainActor
    mutating func advance(
        by frameTime: Float, speeds: ActorMovementSpeeds = ActorMovementSpeeds(),
        hooks: NPCPathClipHooks? = nil
    ) {
        clipStep = .zero
        guard !speeds.isFighting || isCoasting else {
            return turnInCombat(by: frameTime, speeds: speeds)
        }
        switch phase {
        case .settled: return
        case .unchecked: chooseClip(hooks: hooks)
        case let .loading(clip): load(clip, hooks: hooks)
        case var .playing(motion):
            (clipStep, yaw) = motion.advance(by: frameTime)
            turnController = AngleController()
            phase = motion.isFinished ? .settled : .playing(motion)
            return
        case .steering, .runningOut: break
        }
        // Short slices end the turn at the same heading at any frame rate.
        let slices = max((max(frameTime, 0) / Self.slice).rounded(.up), 1)
        for _ in 0 ..< Int(slices) {
            turn(by: frameTime / slices, speeds: speeds)
        }
    }

    /// The longest step of a turn, in seconds.
    private static let slice: Float = 1.0 / 480

    private mutating func turn(by time: Float, speeds: ActorMovementSpeeds) {
        switch phase {
        case .settled, .playing: return
        case .steering: steer(by: time, speeds: speeds)
        case .unchecked, .loading, .runningOut: runOut(by: time, speeds: speeds)
        }
    }

    @MainActor
    private mutating func chooseClip(hooks: NPCPathClipHooks?) {
        guard let hooks, pace != .faceTarget else {
            phase = .steering
            return
        }
        if let pathEnd {
            guard case let .clip(clip) = pathEnd.choice else {
                self.pathEnd = nil
                phase = .steering
                return
            }
            return load(clip, hooks: hooks)
        }
        guard let clips = hooks.endClips(actor, facts) else { return }
        guard let clip = clips.first else {
            (phase, check) = (.steering, "no clips")
            return
        }
        load(clip, hooks: hooks)
    }

    /// The actor stands until the clip set is there, with no time limit. No normal turn
    /// follows an idle that the graph refuses.
    @MainActor
    private mutating func load(_ clip: NPCPathClip, hooks: NPCPathClipHooks?) {
        switch hooks?.prepare(actor, clip.event) {
        case .missing, nil:
            (phase, check) = (.steering, "no clip set for \(clip.event)")
        case .loading:
            phase = .loading(clip)
            return
        case .ready:
            let motion = ClipMotion(
                clip.track, from: place, to: wantedPlace(of: clip),
                flow: ClipMotion.Flow(startTurnRate: turnController.rate)
            )
            if hooks?.play(actor, clip.event) == true {
                (phase, check) = (.playing(motion), "played \(clip.event)")
            } else {
                (phase, check) = (.settled, "graph refused \(clip.event)")
                turnController = AngleController()
            }
        }
        pathEnd = nil
    }

    private var place: ClipPlace {
        ClipPlace(position: SIMD2(feetPosition.x, feetPosition.y), yaw: yaw)
    }

    /// The exact goal, else where the clip ends when that is inside the goal's radius.
    private func wantedPlace(of clip: NPCPathClip) -> ClipPlace {
        let radius = pathEnd?.goalRadius ?? NavigationPathQuery.actorGoalRadius
        let reaches = simd_length(clip.track.travel) <= radius
        let end = reaches ? place.end(of: clip.track).position : place.position
        return ClipPlace(position: pathEnd?.place ?? end, yaw: targetYaw)
    }

    /// The conditions see an actor that stands at the goal of its path.
    private var facts: ReferenceMotionFacts {
        ReferenceMotionFacts(
            position: feetPosition, rotation: transform.rotation, pathTarget: feetPosition,
            pathingCheck: PathingCheckValues(
                pathDirection: SIMD2(cosf(targetYaw), sinf(targetYaw)), targetSpeed: 0
            )
        )
    }

    private mutating func steer(by frameTime: Float, speeds: ActorMovementSpeeds) {
        guard let type = speeds.speeds, type.rotateInPlaceWalk > 0 else {
            yaw = NPCYawMath.turn(
                from: yaw, to: targetYaw, maximum: turnRate * max(frameTime, 0)
            )
            phase = abs(error) < Self.settleTolerance ? .settled : .steering
            return
        }
        yaw += turnController.step(
            error: error, maximumRate: type.rotateInPlaceWalk,
            acceleration: acceleration(
                type, seconds: pace.seconds(race: speeds.ramp?.angularAccelerationTime)
            ),
            deltaTime: frameTime
        )
        if isFaced {
            phase = hasRate ? .runningOut : .settled
        }
    }

    private mutating func runOut(by frameTime: Float, speeds: ActorMovementSpeeds) {
        let rate = turnController.rate
        let time = max(frameTime, 0)
        let drop = speeds.speeds.map {
            acceleration($0, seconds: NPCTurnPace.plain.seconds(race: nil)) * time
        } ?? abs(rate)
        let left = rate < 0 ? min(rate + drop, 0) : max(rate - drop, 0)
        // A frame longer than the rest of the turn covers only that rest.
        let share = drop > 0 ? min(abs(rate) / drop, 1) : 1
        yaw += (rate + left) / 2 * time * share
        turnController = AngleController(rate: left)
        if phase == .runningOut, !hasRate {
            turnController = AngleController()
            phase = .settled
        }
    }

    private func acceleration(_ type: MovementType.Speeds, seconds: Float) -> Float {
        AngleController.acceleration(
            rate: turnController.rate, turnRate: type.rotateInPlaceRun, time: seconds
        )
    }

    /// A fighter that faces its enemy reads no list and has its own rates
    /// (docs/skyrim/ai/navigation.md).
    private mutating func turnInCombat(by frameTime: Float, speeds: ActorMovementSpeeds) {
        pathEnd = nil
        guard !isFaced else {
            turnController = AngleController()
            phase = .settled
            return
        }
        phase = .steering
        guard let type = speeds.speeds, type.rotateInPlaceRun > 0 else {
            yaw = NPCYawMath.turn(
                from: yaw, to: targetYaw, maximum: turnRate * max(frameTime, 0)
            )
            return
        }
        guard let ramp = speeds.ramp else {
            let limit = type.combatTurnRate * max(frameTime, 0)
            yaw += min(max(error, -limit), limit)
            return
        }
        yaw += turnController.step(
            error: error, maximumRate: type.combatTurnRate,
            acceleration: acceleration(type, seconds: ramp.angularAccelerationTime),
            deltaTime: frameTime
        )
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
