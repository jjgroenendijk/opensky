// Where input, the behavior graph and the capsule controller meet. Each step has one
// horizontal source: the clip's root travel while the graph says that the clip moves the
// player (`GraphMotionDrive`), else the gait speed. The controller owns vertical motion.
// See docs/skyrim/world/walk-mode.md.

public import OpenSkyBehavior
public import OpenSkyCombatInterface
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

nonisolated public final class LocomotionBridge {
    public let configuration: PlayerMovementConfiguration
    /// The graph this bridge feeds, or nil. A nil graph is a supported
    /// configuration and not a degraded one: locomotion still resolves, and
    /// every write and event is dropped rather than queued, which is why item
    /// 14.6 can attach a real graph mid-session with nothing to replay.
    public private(set) var graph: BehaviorGraphInstance?
    /// The first-person graph, run beside the third-person one. Nil until attached, or on
    /// an install with no first-person files; then no arms are drawn.
    public private(set) var firstPersonGraph: BehaviorGraphInstance?
    /// The water at a world point, or nil where there is none.
    public var sampleWater: ((SIMD3<Float>) -> WaterReading?)?
    public var waterPushRace = WaterPushRace.normal
    /// Where on the body the player floats; the app sets it from the camera view.
    /// The pose the last graph update produced, published here because only this steps
    /// the graph, on the simulation clock (SkinnedPosePlayback.swift).
    public let pose: SkinnedPoseBuffer
    /// The same, for the first-person rig. A separate buffer because the two
    /// graphs pose two different skeletons and a shared one would hand the
    /// arms the body's bones.
    public let firstPersonPose = SkinnedPoseBuffer()

    /// This frame's intent. The renderer writes it once per frame; every fixed
    /// step in that frame reads the same value.
    public var intent: LocomotionIntent = .still
    /// The player's speed adjustments: `SpeedMult` and worn weight.
    public var movement = ActorMovementSpeeds()
    public var walksOnWater: Bool {
        movement.walksOnWater
    }

    /// This frame's melee intent, kept out of `intent` because the fixed step never reads
    /// it; the melee runtime does at frame rate. One input path still feeds both.
    public private(set) var meleeIntent: MeleeIntent = .still

    /// This frame's archery intent, like `meleeIntent`. `hasBowEquipped` stays false here;
    /// the app fills it from the equipped set.
    public private(set) var archeryIntent: ArcheryIntent = .still

    /// Whether the shout key is held this frame.
    public internal(set) var isShoutHeld = false

    /// A forced gait, or nil. It forces the
    /// graph inputs and gait speed only; water, gravity and collision are untouched, so a
    /// forced `swim` swims on dry floor.
    var forcedGait: LocomotionGait?
    /// False while the stamina bar is empty: a held sprint key runs instead.
    public var isSprintAllowed = true
    /// Papyrus `Debug.SetFootIK`.
    public var footIk = true
    /// False while the player carries more than its carry weight: run and sprint walk.
    public var isRunAllowed = true
    /// True while the player holds an item too heavy to run with (docs/skyrim/physics/grab.md).
    public var isCarryingHeavyItem = false
    /// What combat, magic, and the camera report this frame, for the actor-state
    /// graph inputs (ActorStateGraphCore.swift).
    public var actorState = ActorStateGraphInputs()
    /// False for a mount's bridge: a horse graph is not the player's, and it tags its
    /// own `iState`.
    public var isPlayerGraph = true

    public private(set) var status: LocomotionStatus
    /// Third-person graph events awaiting consumers. Only that graph feeds it, or every
    /// footstep would play twice. See LocomotionGraphEventQueue.swift.
    public let graphEvents: LocomotionGraphEventQueue
    /// The footstep director's and melee runtime's cursors into `graphEvents`, so both see
    /// every event. Registered in `init` (the queue drops what no cursor can read) and
    /// owned here, so a replaced bridge cannot leave a stale cursor.
    public let footstepEventConsumer: LocomotionGraphEventQueue.Consumer
    public let meleeEventConsumer: LocomotionGraphEventQueue.Consumer
    /// The archery runtime's cursor.
    public let archeryEventConsumer: LocomotionGraphEventQueue.Consumer
    /// The ragdoll runtime's cursor.
    public let ragdollEventConsumer: LocomotionGraphEventQueue.Consumer
    /// The animation event coordinator's cursor: sounds, camera shake, head tracking.
    public let animationEventConsumer: LocomotionGraphEventQueue.Consumer
    /// The magic coordinator's cursor: the frame a shout or a hand spell fires.
    public let magicEventConsumer: LocomotionGraphEventQueue.Consumer
    /// The mount coordinator's cursor: the paired clips' end events.
    public let mountEventConsumer: LocomotionGraphEventQueue.Consumer
    private let castEventConsumer: LocomotionGraphEventQueue.Consumer
    /// Hears the events of each graph update, and gives the events the graph takes before its
    /// next update (docs/skyrim/magic/casting-graph.md).
    public var answerGraphEvents: (@MainActor ([String]) -> [String])?
    /// The camera's events from either graph, such as `ZeroOutCameraPitch` and `weaponDraw`,
    /// until the camera reads them.
    var cameraEvents: [String] = []

    private var previousYaw: Float?
    var wasMoving = false
    var wasSprinting = false
    /// Whether the graph fired `JumpLandEnd` on the last update.
    private var graphLandingEnded = false
    /// The `iCombatStance` the riding graph was last told about.
    var wasCombatStance = false
    private var wasSneaking = false
    private var wasSwimming = false
    /// The swim edge the graph was last told about. Kept apart from
    /// `wasSwimming`, which drives the water-depth hysteresis: a forced swim
    /// gait must reach the graph without also telling `swimSurface` that the
    /// capsule is already in water and may leave at the shallower threshold.
    private var wasGraphSwimming = false
    var wasGrounded = true
    /// False until a step sees the capsule standing. A reset leaves `isGrounded` false,
    /// and reporting that change would fake a landing on every teleport, so ground events
    /// start once standing.
    private var hasGroundSample = false
    private var isAirborneFromJump = false
    /// True on the step that raises a requested idle, whose start may move the player.
    private var idleStartsThisStep = false
    private var pendingJump = false
    /// The actor's full scale, which its jump height follows.
    public var jumpScale: Float = 1
    /// An idle the graph has not taken yet, because its current state has no
    /// transition for it, such as a landing, and the state the idle enters.
    var pendingIdle: (event: String, state: String?)?

    public init(
        configuration: PlayerMovementConfiguration,
        graph: BehaviorGraphInstance? = nil,
        sampleWater: ((SIMD3<Float>) -> WaterReading?)? = nil,
        pose: SkinnedPoseBuffer = SkinnedPoseBuffer()
    ) {
        self.pose = pose
        let events = LocomotionGraphEventQueue()
        graphEvents = events
        footstepEventConsumer = events.addConsumer()
        meleeEventConsumer = events.addConsumer()
        archeryEventConsumer = events.addConsumer()
        ragdollEventConsumer = events.addConsumer()
        animationEventConsumer = events.addConsumer()
        magicEventConsumer = events.addConsumer()
        mountEventConsumer = events.addConsumer()
        castEventConsumer = events.addConsumer()
        self.configuration = configuration
        self.graph = graph
        self.sampleWater = sampleWater
        status = LocomotionStatus(graphAvailable: graph != nil)
        seedPerspectiveVariables()
    }

    /// Plans one fixed step: writes engine state into the graph, advances the
    /// graph, and answers with the displacement the controller should attempt.
    ///
    /// A zero-length step is a total no-op — no variable write, no event, no
    /// graph update, no latch consumed — because a paused frame must advance
    /// nothing and fire nothing (docs/skyrim/ui/menu-mode.md).
    public func plan(_ state: LocomotionStepState) -> LocomotionStepPlan {
        guard state.dt > 0 else {
            status.lastPlan = .still
            return .still
        }
        let water = sampleWater?(state.feetPosition)
        var swim = swimSurface(water, at: state, wasSwimming: wasSwimming)
        idleStartsThisStep = false
        let jumpImpulse = resolveJump(state: state, swimSurface: swim)
        if jumpImpulse != nil {
            swim = nil
        }
        let swims = playsSwim(against: swim, at: state)
        let gait = resolveGait(swimming: swims)
        let direction = intentDirection(yaw: state.yaw)
        let moving = direction != SIMD2<Float>()

        writeVariables(state: state, gait: gait, direction: direction, moving: moving)
        idleStartsThisStep = pendingIdle != nil
        if let pendingIdle {
            raise(pendingIdle.event)
            self.pendingIdle = nil
        }
        raiseEdgeEvents(
            moving: moving, gait: gait, swimming: swims || gait == .swim,
            footing: (jumping: jumpImpulse != nil, grounded: state.isGrounded)
        )
        let rootMotion = advanceGraph(deltaTime: state.dt)

        var plan = LocomotionStepPlan()
        plan.jumpImpulse = jumpImpulse
        plan.swimSurfaceHeight = swim
        let resolved = resolveDisplacement(
            rootMotion: rootMotion,
            direction: direction,
            gait: gait,
            state: state
        )
        plan.horizontalDisplacement = resolved.displacement
        plan.motionSource = resolved.source
        meetWater(&plan, water: water, at: state)

        previousYaw = state.yaw
        // The graph leaves its movement states for the fall and stands when the landing
        // clip ends, so it hears `moveStart` and `sprintStart` again on the next step.
        wasMoving = moving && !graphLandingEnded
        wasSprinting = gait == .sprint && !graphLandingEnded
        wasSneaking = isSneakingNow
        wasSwimming = swim != nil
        wasGraphSwimming = swims || gait == .swim
        wasGrounded = state.isGrounded
        hasGroundSample = hasGroundSample || state.isGrounded
        status.update(gait: gait, plan: plan, state: state, waterSurface: swim)
        return plan
    }

    /// Attaches or detaches the graph and resets edge state, so a new graph hears no old
    /// transitions. Called once `0_master.hkx` has loaded.
    func attach(graph: BehaviorGraphInstance?) {
        self.graph = graph
        reset()
    }

    /// Attaches (or detaches) the first-person graph. Separate from `attach`
    /// because the two load independently: an install can ship a usable
    /// third-person set and a broken `_1stperson` one, and that has to leave
    /// the player walking rather than take the whole graph down.
    func attachFirstPerson(graph: BehaviorGraphInstance?) {
        firstPersonGraph = graph
        reset()
    }

    /// Both graphs start again from their start states, as after a death the player
    /// stands up from a load or a new game.
    public func restartGraphs() {
        graph?.restart()
        firstPersonGraph?.restart()
        reset()
    }

    /// Forgets the edge state so the next step raises no stale transition.
    /// Called when walk mode is entered or the player is teleported. The feet stay
    /// where the player now stands, because fly mode never steps to set them again.
    public func reset(feet: SIMD3<Float>? = nil) {
        let feet = feet ?? status.feetPosition
        previousYaw = nil
        wasMoving = false
        wasSprinting = false
        wasCombatStance = false
        wasSneaking = false
        wasSwimming = false
        wasGraphSwimming = false
        wasGrounded = true
        graphLandingEnded = false
        hasGroundSample = false
        isAirborneFromJump = false
        pendingJump = false
        graphEvents.clear()
        intent = .still
        meleeIntent = .still
        archeryIntent = .still
        isShoutHeld = false
        status = LocomotionStatus(
            graphAvailable: graph != nil, firstPersonGraphAvailable: firstPersonGraph != nil
        )
        status.feetPosition = feet
        pose.clear()
        firstPersonPose.clear()
        seedPerspectiveVariables()
    }

    /// Lends a write of the status snapshot to the satellite file.
    ///
    /// `private(set)` is scoped to this file, and the first-person half of the
    /// bridge lives in `LocomotionBridgeFirstPerson.swift`. Lending one
    /// narrow mutation is what keeps the setter closed to everyone else rather
    /// than widening it for the whole module.
    public func updateStatus(_ change: (inout LocomotionStatus) -> Void) {
        change(&status)
    }

    // MARK: - Resolution

    private func resolveGait(swimming: Bool) -> LocomotionGait {
        if let forcedGait {
            return forcedGait
        }
        if swimming {
            return .swim
        }
        if intent.sneak {
            return .sneak
        }
        guard isRunAllowed, !isCarryingHeavyItem, movement.canRun else { return .walk }
        if intent.sprint, isSprintAllowed {
            return .sprint
        }
        return intent.run ? .run : .walk
    }

    /// The one-shot takeoff impulse, or nil. A jump needs solid ground: it is
    /// dropped in the air rather than queued, which is what stops a held key
    /// from turning into a second jump the moment the capsule lands.
    /// A swimmer near the surface jumps out of the water, twice as high.
    /// An idle sent this step counts before the step raises it.
    private var isSyncedThisStep: Bool {
        idleStartsThisStep || pendingIdle != nil
            || graph?.variable(named: LocomotionGraphNames.isSynced)?.boolValue ?? false
    }

    private func resolveJump(state: LocomotionStepState, swimSurface: Float?) -> Float? {
        guard pendingJump else { return nil }
        pendingJump = false
        // The game refuses the Jump action while a paired clip places the player.
        guard !isSyncedThisStep else { return nil }
        guard let swimSurface else {
            guard state.isGrounded else { return nil }
            isAirborneFromJump = true
            return takeoffSpeed
        }
        let impulse = swimJumpImpulse(state: state, surface: swimSurface)
        isAirborneFromJump = impulse != nil
        return impulse
    }

    /// The takeoff grows with the root of the scale, so the jump height grows with the scale.
    var takeoffSpeed: Float {
        configuration.jumpTakeoffSpeed.value * jumpScale.squareRoot()
    }

    /// The step's horizontal displacement and where it came from.
    private func resolveDisplacement(
        rootMotion: BehaviorRootMotion?,
        direction: SIMD2<Float>,
        gait: LocomotionGait,
        state: LocomotionStepState
    ) -> (displacement: SIMD2<Float>, source: LocomotionMotionSource) {
        // The graph says who moves the player; a clip with no travel then keeps it in place.
        // In the air the wanted velocity is the input at the ground speed, whatever the jump
        // clip carries.
        let airborne = !state.isGrounded && gait != .swim
        let drive = GraphMotionDrive { name in graph?.isSet(name) ?? false }
        if drive.clipMoves, !airborne {
            let travel = rootMotion.flatMap { $0.isExtracted ? $0.translation : nil } ?? .zero
            let local = SIMD2<Float>(travel.x, travel.y)
            // Root travel is in the character's own frame; the character faces
            // the level camera yaw, so it rotates by the same angle the input
            // direction is built from.
            let forward = SIMD2<Float>(cosf(state.yaw), sinf(state.yaw))
            let right = SIMD2<Float>(sinf(state.yaw), -cosf(state.yaw))
            return (forward * local.y + right * local.x, .rootMotion)
        }
        guard direction != SIMD2<Float>() else { return (SIMD2<Float>(), .idle) }
        return (
            direction * speed(of: gait, along: direction, yaw: state.yaw) * state.dt,
            .configuredSpeed
        )
    }

    // MARK: - Graph

    private func writeVariables(
        state: LocomotionStepState,
        gait: LocomotionGait,
        direction: SIMD2<Float>,
        moving: Bool
    ) {
        let turn = previousYaw.map { Self.shortestAngle(from: $0, to: state.yaw) } ?? 0
        let turnDelta = Self.turnRate(radians: turn, seconds: state.dt)
        write(
            .real(moving ? speed(of: gait, along: direction, yaw: state.yaw) : 0),
            to: LocomotionGraphNames.speed
        )
        write(
            .real(Self.graphDirection(of: direction, yaw: state.yaw)),
            to: LocomotionGraphNames.direction
        )
        write(.real(turnDelta), to: LocomotionGraphNames.turnDelta)
        write(.bool(gait == .sprint), to: LocomotionGraphNames.isSprinting)
        write(.bool(gait == .sneak), to: LocomotionGraphNames.isSneaking)
        write(.int(gait == .sneak ? 1 : 0), to: LocomotionGraphNames.isInSneak)
        write(.bool(isAirborneFromJump || !state.isGrounded), to: LocomotionGraphNames.inJumpState)
        write(.real(configuration.walkSpeed.value), to: LocomotionGraphNames.speedWalk)
        write(.real(configuration.runSpeed.value), to: LocomotionGraphNames.speedRun)
        writeCharacterVariables(state: state)
        writeActorState(gait: gait)
    }
}

nonisolated extension LocomotionBridge {
    /// Takes this frame's intent from the drained camera input. Jump is latched
    /// here rather than consumed, so a press between two rendered frames still
    /// reaches a fixed step.
    public func acceptFrame(_ input: CameraInput) {
        intent = LocomotionIntent(
            moveForward: input.moveForward,
            moveRight: input.moveRight,
            run: input.isRunning,
            sprint: input.sprint,
            sneak: input.sneak,
            jump: input.jump
        )
        meleeIntent = MeleeIntent(
            attack: input.attack,
            block: input.block,
            toggleWeaponDrawn: input.toggleWeaponDrawn,
            attackHeld: input.attackHeld,
            deltaTime: input.dt,
            moveForward: input.moveForward,
            moveRight: input.moveRight
        )
        archeryIntent = ArcheryIntent(
            drawing: input.attackHeld, deltaTime: input.dt, zooming: input.block
        )
        isShoutHeld = input.shout
        if input.jump {
            pendingJump = true
        }
    }
}

nonisolated extension LocomotionBridge {
    /// A frame can hold several graph updates, so the answers cannot wait for a frame step.
    private func raiseAnswers() {
        let heard = graphEvents.drain(castEventConsumer)
        guard !heard.isEmpty, let answerGraphEvents else { return }
        MainActor.assumeIsolated { answerGraphEvents(heard) }.forEach(raise)
    }

    /// The paired clips' end events since the mount coordinator last asked.
    @discardableResult public func drainMountEvents() -> [String] {
        graphEvents.drain(mountEventConsumer)
    }
}

nonisolated extension LocomotionBridge {
    /// Steps every attached graph and returns the third-person root travel. The
    /// first-person graph's root motion is dropped, so the capsule is driven once.
    func advanceGraph(deltaTime: Float) -> BehaviorRootMotion? {
        requestWeaponClips()
        advanceFirstPersonGraph(deltaTime: deltaTime)
        guard let graph else { return nil }
        let result = graph.update(deltaTime: deltaTime)
        noteStateTags()
        graphLandingEnded = result.firedEvents
            .contains { $0.name == LocomotionGraphNames.jumpLandEnd }
        status.noteGraphUpdate(events: result.firedEvents)
        graphEvents.enqueue(result.firedEvents, unbound: result.unboundEvents)
        noteCameraEvents(result.firedEvents.compactMap(\.name))
        if !result.bones.isEmpty {
            pose.publish(result.bones)
        }
        raiseAnswers()
        return result.rootMotion
    }
}

nonisolated extension LocomotionBridge {
    /// Tells the graphs that the movement started or stopped. The variable picks the start
    /// state of the standing and the moving machines, so it comes first.
    func raiseMove(_ starts: Bool) {
        write(.int(starts ? 1 : 0), to: LocomotionGraphNames.syncIdleLocomotion)
        raise(starts ? LocomotionGraphNames.moveStart : LocomotionGraphNames.moveStop)
    }

    /// Raises the transitions this step crossed, in a fixed order so a step
    /// that changes several things at once still produces the same event
    /// sequence on every run.
    private func raiseEdgeEvents(
        moving: Bool,
        gait: LocomotionGait,
        swimming: Bool,
        footing: (jumping: Bool, grounded: Bool)
    ) {
        let (jumping, grounded) = footing
        if moving != wasMoving {
            raiseMove(moving)
        }
        let sprinting = gait == .sprint
        if sprinting != wasSprinting {
            raise(sprinting ? LocomotionGraphNames.sprintStart : LocomotionGraphNames.sprintStop)
        }
        let sneaking = isSneakingNow
        if sneaking != wasSneaking {
            raise(sneaking ? LocomotionGraphNames.sneakStart : LocomotionGraphNames.sneakStop)
        }
        if swimming != wasGraphSwimming {
            raise(swimming ? LocomotionGraphNames.swimStart : LocomotionGraphNames.swimStop)
        }
        // An idle that starts this step, or a paired clip that runs, places the player: the
        // game refuses the Jump, Fall, and Land actions then.
        if isSyncedThisStep {
            return
        } else if jumping {
            raise(LocomotionGraphNames.jumpUp)
        } else if hasGroundSample, grounded, !wasGrounded {
            // Landing is the controller's observation, not the graph's: the
            // graph is told that the capsule arrived.
            isAirborneFromJump = false
            raise(LocomotionGraphNames.jumpLand)
        } else if hasGroundSample, !grounded, wasGrounded {
            raise(LocomotionGraphNames.jumpFall)
        }
    }
}
