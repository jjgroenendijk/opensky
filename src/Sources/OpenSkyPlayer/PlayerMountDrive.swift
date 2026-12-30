// The ridden mount's movement. It runs the mount's own graph through a second
// locomotion bridge and capsule, so the horse plays its own gaits, and the rider's
// graph only follows (LocomotionBridgeRiding.swift). See docs/skyrim/world/riding.md.

public import OpenSkyBehavior
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

/// What starting a mount drive needs.
public struct PlayerMountDriveStart {
    public let mount: ReferenceKey
    public let kind: MountKind
    public let saddleBone: String
    public let feet: SIMD3<Float>
    /// Walk yaw, counter-clockwise from +X.
    public let yaw: Float
    /// The mount's graph, lent by the actor graphs, and the buffer its playback draws.
    public let graph: BehaviorGraphInstance?
    public let pose: SkinnedPoseBuffer
    public let configuration: PlayerMovementConfiguration
    /// The race's angular acceleration time, in seconds (`HorseRace` 0.25).
    public var angularAccelerationTime: Float = 1
    /// The mount's own body, its scale, and how it leans when the ride starts.
    public var shape = ActorBodyShape(halfExtents: nil, sizing: .creature, scale: 1)
    public var scale: Float = 1
    public var tilt = GroundTilt()
    /// The axes the mount's race leans on.
    public var tiltFlags = GroundTiltFlags()
    /// The race's mount camera offset (`HorseRace` (0, -300, 0)).
    public var cameraOffset = SIMD3<Float>(0, -300, 0)
    /// What the mount's race decides about a current's push.
    public var waterPushRace = WaterPushRace.normal
    /// The race's flight radius times the mount's scale (`DragonRace` 400); 0 for none.
    public var flightRadius: Float = 0

    public init(
        mount: ReferenceKey, kind: MountKind, saddleBone: String, feet: SIMD3<Float>,
        yaw: Float, graph: BehaviorGraphInstance?, pose: SkinnedPoseBuffer,
        configuration: PlayerMovementConfiguration
    ) {
        self.mount = mount
        self.kind = kind
        self.saddleBone = saddleBone
        self.feet = feet
        self.yaw = yaw
        self.graph = graph
        self.pose = pose
        self.configuration = configuration
    }
}

public final class PlayerMountDrive {
    public let mount: ReferenceKey
    public let kind: MountKind
    public let saddleBone: String
    public let bridge: LocomotionBridge
    public private(set) var walk: WalkController
    /// Walk yaw, counter-clockwise from +X.
    public private(set) var heading: Float
    public private(set) var motion = MountMotion.still
    /// The heading controller; its rate is the turn the mount has built up.
    public private(set) var turn = AngleController()
    /// The speed asked of the mount's graph, as a share of its gait, ramped over
    /// `MountRules.speedRampTime`.
    public private(set) var throttle: Float = 0
    /// False during the mount and dismount clips, and for a dragon, which the rider
    /// does not steer: it flies (`fly(toward:deltaTime:world:)`).
    public var isSteerable = false
    public var settings = MountSettings.vanilla
    /// A dragon's flight; nil for a horse.
    public private(set) var flight: DragonFlightState?
    public var flightSettings = DragonFlightSettings.standard
    /// The lean of the walking mount to the ground.
    public private(set) var tilt: GroundTilt
    private var tiltHold = GroundTiltHold()
    private let tiltFlags: GroundTiltFlags
    private let shape: ActorBodyShape
    private let scale: Float
    private let bodyScale: Float
    let events: LocomotionGraphEventQueue.Consumer
    let configuration: PlayerMovementConfiguration
    let angularAccelerationTime: Float
    private let waterPushRace: WaterPushRace
    public let cameraOffset: SIMD3<Float>

    public init(_ start: PlayerMountDriveStart) {
        cameraOffset = start.cameraOffset
        angularAccelerationTime = start.angularAccelerationTime
        waterPushRace = start.waterPushRace
        mount = start.mount
        kind = start.kind
        saddleBone = start.saddleBone
        heading = start.yaw
        shape = start.shape
        scale = start.scale
        bodyScale = start.shape.scale
        tilt = start.tilt
        tiltFlags = start.tiltFlags
        walk = WalkController(
            feet: start.feet, shape: start.shape, configuration: start.configuration
        )
        bridge = LocomotionBridge(
            configuration: start.configuration, graph: start.graph, pose: start.pose
        )
        bridge.isPlayerGraph = false
        events = bridge.graphEvents.addConsumer()
        configuration = start.configuration
        if start.kind == .dragon {
            flight = DragonFlightState(feet: start.feet, yaw: start.yaw)
        }
    }

    /// Steps the mount by one input frame, steered by the rider's input against the
    /// camera yaw. Returns the events its graph fired.
    public func advance(
        input: CameraInput, cameraYaw: Float, weaponDrawn: Bool, world: MountStepWorld
    ) -> [String] {
        let deltaTime = min(max(input.dt, 0), WalkController.maximumFrameTime)
        let steerable = isSteerable && kind == .horse
        var mountTurn = MountRules.MountTurn(
            controller: turn,
            limits: MountRules.TurnLimits(
                maximumRate: turnRate, accelerationTime: angularAccelerationTime
            ),
            deltaTime: deltaTime
        )
        let steer = steerable
            ? MountRules.steer(
                heading: heading, push: (input.moveForward, input.moveRight),
                cameraYaw: cameraYaw, turn: &mountTurn
            )
            : MountSteer(heading: heading, throttle: 0)
        turn = mountTurn.controller
        throttle = MountRules.rampThrottle(throttle, toward: steer.throttle, deltaTime: deltaTime)
        let start = walk.feetPosition
        let previousHeading = heading
        heading = steer.heading
        var mountInput = CameraInput(dt: input.dt)
        mountInput.moveForward = throttle
        mountInput.boost = input.boost
        mountInput.alwaysRun = input.alwaysRun
        mountInput.sprint = steerable && input.sprint
        if steerable, input.jump {
            let moving = throttle > 0
            mountInput.jump = moving
            bridge.raise(moving ? MountGraphNames.forwardJumpStart : MountGraphNames.standingRearUp)
        }
        raiseStance(weaponDrawn)
        bridge.acceptFrame(mountInput)
        walk.tilt = tilt
        walk.update(
            frameTime: input.dt, yaw: heading, sampleGround: world.sampleGround,
            collisionQuery: world.collisionQuery,
            plan: { state in self.planStep(state, world: world) }
        )
        if let place = world.heldPlace(walk.feetPosition, walk.isGrounded) {
            walk.putBack(to: place)
        }
        let travel = walk.feetPosition - start
        motion = MountMotion(
            speed: deltaTime > 0 ? simd_length(SIMD2(travel.x, travel.y)) / deltaTime : 0,
            turnDelta: remainder(heading - previousHeading, 2 * Float.pi),
            isSprinting: bridge.status.gait == .sprint && throttle > 0
        )
        lean(wantsMove: throttle > 0, deltaTime: deltaTime, world: world)
        return bridge.graphEvents.drain(events)
    }

    /// One step of the mount's graph. A current pushes the mount as it pushes any actor
    /// (docs/skyrim/physics/water-physics.md#actors-in-a-current).
    private func planStep(
        _ state: LocomotionStepState, world: MountStepWorld
    ) -> LocomotionStepPlan {
        var plan = bridge.plan(state)
        plan.applyCurrent(
            world.sampleWater(state.feetPosition), state: state,
            maximumSpeed: bridge.currentSpeedLimit(isSwimming: plan.isSwimming) * bodyScale,
            race: waterPushRace
        )
        return plan
    }

    /// A ridden mount leans with the ground as it does with no rider
    /// (docs/skyrim/actors/actor-tilt.md#when-the-tilt-updates).
    private func lean(wantsMove: Bool, deltaTime: Float, world: MountStepWorld) {
        guard tiltFlags != GroundTiltFlags() || tilt != GroundTilt() else { return }
        tiltHold.note(
            yaw: heading, wantedSpeed: wantsMove ? .infinity : 0, isMoving: motion.speed > 0,
            frameTime: deltaTime
        )
        guard tiltHold.seconds > 0 else { return }
        let target = walk.groundTilt(
            yaw: heading, flags: tiltFlags,
            probes: GroundTiltProbes(
                scale: scale, sampleGround: world.sampleGround,
                collisionQuery: world.collisionQuery
            )
        )
        tilt.approach(target, frameTime: deltaTime)
    }

    /// The movement type's turn rate while moving: rotate while moving run, else rotate
    /// in place run, else the old fixed rate.
    private var turnRate: Float {
        guard let speeds = configuration.walkingTypeSpeeds else { return settings.turnRate }
        return speeds.rotateWhileMovingRun ?? speeds.rotateInPlaceRun
    }

    /// The mount's draw transform: feet and heading. A dragon in the air is where its
    /// flight holds it.
    public var transform: (feet: SIMD3<Float>, yaw: Float) {
        guard let flight, flight.phase.isFlying else { return (walk.feetPosition, heading) }
        return (flight.feet, heading)
    }

    /// The mount falls, jumps, or is thrown. One that swims is not in the air.
    var isInAir: Bool {
        !walk.isGrounded && !walk.isSwimming && walk.verticalVelocity != 0
    }

    /// Steps a dragon toward `goal`: the flight moves it and its graph follows. Returns
    /// the events its graph fired and the flight's own events. `speedLimit` caps the cruise,
    /// less so on a steep path.
    func fly(
        toward goal: DragonFlightGoal, deltaTime: Float, world: MountStepWorld,
        speedLimit: Float? = nil
    ) -> (graph: [String], flight: [DragonFlightEvent]) {
        guard var state = flight else { return ([], []) }
        let step = min(max(deltaTime, 0), WalkController.maximumFrameTime)
        if !state.phase.isFlying {
            state.feet = walk.feetPosition
            state.yaw = heading
        }
        let start = state.feet
        var capped = flightSettings
        if let speedLimit {
            capped.cruiseSpeed = RiddenDragonTravel.speed(
                wanted: capped.cruiseSpeed, cap: speedLimit, pitch: state.pitch
            )
        }
        let result = DragonFlightRules.step(
            (state, goal), settings: capped, deltaTime: step,
            ground: { world.sampleGround($0)?.lookupHeight }
        )
        let previousHeading = heading
        state = result.state
        if !state.phase.isFlying, let place = world.heldPlace(state.feet, true) {
            state.feet = place
            walk.putBack(to: place)
        }
        flight = state
        heading = state.yaw
        let travel = state.feet - start
        motion = MountMotion(
            speed: step > 0 ? simd_length(SIMD2(travel.x, travel.y)) / step : 0,
            turnDelta: remainder(heading - previousHeading, 2 * Float.pi),
            pitch: state.phase.isFlying ? state.pitch : 0
        )
        if result.events.contains(.landed) {
            walk = WalkController(feet: state.feet, shape: shape, configuration: configuration)
        }
        bridge.advanceFlying(
            deltaTime: step, body: (state.feet, motion),
            events: result.events.compactMap(DragonFlightGraphNames.event(for:)),
            inputs: DragonFlightGraphNames.inputs(state, settings: flightSettings)
        )
        return (bridge.graphEvents.drain(events), result.events)
    }

    /// The dragon plans its way again, from where it is.
    func startNewFlightPath() {
        flight?.startNewPath()
    }

    /// The dragon of a loaded save goes on in the air. Its graph starts on the ground, and
    /// changes to the cruise with no clip.
    func startInAir() {
        flight = DragonFlightState(feet: walk.feetPosition, yaw: heading, phase: .cruising)
        bridge.raise(DragonFlightGraphNames.cruiseStart)
    }

    /// Raises an event on the mount's graph, such as a dragon's breath.
    func raiseGraphEvent(_ name: String) {
        bridge.raise(name)
    }

    private func raiseStance(_ weaponDrawn: Bool) {
        bridge.write(
            .int(MountGraphNames.combatStanceValue(weaponDrawn)), to: MountGraphNames.combatStance
        )
        if
            let event = MountGraphNames.combatStanceEvent(
                from: bridge.wasCombatStance, to: weaponDrawn
            )
        {
            bridge.raise(event)
        }
        bridge.wasCombatStance = weaponDrawn
    }
}

/// What the session asks of the player's mount each frame. The app's mount adapter
/// conforms: it applies the commands the step returns.
@MainActor
public protocol PlayerMountDriving: AnyObject {
    /// A mount is under the player, in any phase.
    var isMountActive: Bool { get }
    /// The pitch, in radians, the rider's view may take on its mount; `weaponOut` while the
    /// weapon is drawn or being put away.
    func lookPitchRange(weaponOut: Bool) -> ClosedRange<Float>
    /// How far, in radians, a seated player may look down.
    var sittingMaximumLookDown: Float { get }
    /// What the player rides, or nil on foot.
    var mountKind: MountKind? { get }
    /// Where the mount faces, counter-clockwise from +X; nil on foot.
    var mountHeading: Float? { get }
    /// The race's mount camera offset while a mount is under the player, else nil.
    var cameraOffset: SIMD3<Float>? { get }
    /// The point the camera of a horse orbits; nil on foot and on a dragon.
    var viewPivot: SIMD3<Float>? { get }
    /// Steps the mount by one input frame. Nil when no mount is under the player.
    func advanceMount(
        input: CameraInput, cameraYaw: Float, weaponDrawn: Bool, world: MountStepWorld
    ) -> (motion: MountMotion, yaw: Float)?
}
