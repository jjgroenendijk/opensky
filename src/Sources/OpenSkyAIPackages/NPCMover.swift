// One actor's path-following state machine. Split from NPCMovementRuntime so
// the crowd registry and one mover remain independently readable.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyWorldInterface
import simd

public struct NPCMover {
    nonisolated static let waypointTolerance: Float = 12
    nonisolated static let runDistance: Float = 512

    public let actor: ReferenceKey
    public let formID: FormID
    public let scale: Float
    public let capsule: PlayerCapsule
    /// Where the current cell build draws the actor, which the draw delta starts from.
    public internal(set) var authoredPlacement: PlacedReference.Placement
    let configuration: PlayerMovementConfiguration
    public var controller: WalkController
    public var path: NavigationPath
    public var waypointIndex = 0
    public var yaw: Float
    /// How fast the actor may turn, in radians per second. The movement runtime sets it
    /// from `fActorDefaultTurningSpeed`; this start value is that setting's vanilla value.
    public var turnRate: Float = .pi * 2
    /// The race's turn and speed ramps.
    public internal(set) var raceRamp = NPCRaceRamp()
    /// The body's lean to the ground, for a race with a tilt flag.
    public internal(set) var tilt = GroundTilt()
    /// The stored X and Y angles: the look pitch and the unused Y, which a walk keeps.
    let storedAngles: SIMD2<Float>
    /// How long the tilt keeps updating after the last move or turn.
    var tiltHold = GroundTiltHold()
    public var gait: LocomotionGait = .walk
    public var state: NPCMovementState = .moving
    public var repathCount = 0
    /// The newest walk step: what it asked for and how far the body moved.
    public var lastStep: NPCMoveStepReadout?
    var stuckCheck = NPCStuckCheck()
    /// How far a fall took the walker from where it stopped.
    var thrown = SIMD3<Float>.zero
    /// The bodies the walker is near, for the stairs rule of the stuck check.
    var touched = TouchedBodies()
    /// Why the walk failed, once it has given up.
    var failure: NPCPathFailure?
    /// Seconds the walker has pushed against another actor's body without moving.
    var secondsBlockedByActors: Float = 0
    /// The race has flags 2 `0x1` and the game's velocity-obstacle switch is on.
    var usesVelocityObstacles = false
    /// This step's heading from the velocity-obstacle steering, nil to follow the path.
    var steeredHeading: SIMD2<Float>?
    /// The point the walker keeps its face on; nil to face the way it walks.
    public internal(set) var facePoint: SIMD3<Float>?
    /// This step's way along the path, for a walker that faces `facePoint`.
    var facedHeading: SIMD2<Float>?
    /// The open navmesh edges near the walker.
    var openEdges = NPCOpenEdges()
    /// The actors met on this walk, and when the path was planned round them.
    var avoidance = NPCAvoidanceMemory()
    public var currentCell: CellSceneLocation?
    /// Where `currentCell` was last looked up.
    var cellCheckedAt: SIMD3<Float>?
    public let followsStaticPath: Bool
    let opensDoors: Bool
    /// A load door takes time: the walker stands there until `passLoadDoor`.
    let waitsAtLoadDoors: Bool
    let avoidsRoads: Bool
    let water: NavigationWaterAccess
    let doors: NavigationDoorRules
    let targetSpace: NavigationTargetSpace?
    /// The point the walk was asked for, which a new path aims at again.
    let requestedGoal: SIMD3<Float>
    /// Where the walker stood when it asked for its present path.
    var requestStart: SIMD3<Float>
    /// How near to the goal counts as there.
    let goalRadius: Float
    let asksFacing: Bool
    public internal(set) var preferredGait: LocomotionGait?
    let runSlowdown: FollowSettings?
    var walkRunBlend: Float?
    /// Slows down at the harder combat rate, when the race has ramps.
    var brakesHard = false
    let longBody: LongBodyShape?
    let heightScale: Float
    /// Started by a fighter, so no other fighter takes its slot.
    let isCombat: Bool
    let limits: WalkLimits
    /// This step's movement type speeds and their adjustments.
    var movementSpeeds = ActorMovementSpeeds()
    /// Half the x and y sizes of the actor's box, scaled.
    let halfSize: SIMD2<Float>?
    /// The height of the actor's box, scaled.
    let boxHeight: Float
    /// The door the walker used and waits for.
    var awaitedDoor: FormID?
    /// The other actors near this one for the step in progress.
    private(set) var neighbours: [NPCNeighbour] = []
    /// The ones it steers and plans round.
    var avoidableNeighbours: [NPCNeighbour] {
        neighbours.filter { $0.key != limits.ignoredActor }
    }

    /// The jump across a ledge link in progress.
    public internal(set) var hop: NPCLedgeHop?
    public private(set) var isSwimming = false
    /// Where the walker is along the curve of its path.
    var follower: PathCurveFollower
    /// This step's direction from `follower`.
    var curveDirection: SIMD2<Float>?
    /// A static walker crossed its end line and brakes until it has stopped.
    var brakesAtEnd = false
    /// A static walker turns in place at its start until it faces its way.
    var startTurn: NPCStartTurn = .done
    var startMove: NPCStartMovePhase?
    /// The outcome of the last start-moving check, for the state read.
    var startMoveCheck: String?
    /// This frame's step of the clip that moves the walker; nil while the walk does.
    var clipStep: SIMD2<Float>?
    /// Where the walker began to follow the last stretch of its path.
    var lastStretchStart: Float?
    /// How it turns to the goal facing, once it is chosen.
    var endMove: NPCPathEndChoice?
    var endMoveCheck: String?
    /// The turn away from a character an end touched.
    var turnAway: NPCTurnAway?

    /// `drawnPlacement` is where the cell build drew the actor, when that is not
    /// where it starts: an actor parked since the last build of its cell.
    public init(start: NPCMoveStart, drawnPlacement: PlacedReference.Placement? = nil) {
        actor = start.actor
        formID = start.formID
        scale = start.scale
        capsule = start.capsule
        authoredPlacement = drawnPlacement ?? PlacedReference.Placement(
            position: start.placement.position,
            rotation: SIMD3(start.tilt.x, start.tilt.y, start.placement.rotation.z)
        )
        configuration = start.configuration
        path = start.path
        follower = PathCurveFollower(
            start: start.placement.position, path: start.path,
            radius: start.longBody?.endRadius ?? start.capsule.radius
        )
        followsStaticPath = start.followsStaticPath
        opensDoors = start.opensDoors
        waitsAtLoadDoors = start.waitsAtLoadDoors
        avoidsRoads = start.avoidsRoads
        water = start.water
        doors = start.doors
        targetSpace = start.targetSpace
        requestedGoal = start.goal ?? start.path.target
        requestStart = start.placement.position
        goalRadius = start.goalRadius
        asksFacing = start.asksFacing
        preferredGait = start.gait
        runSlowdown = start.runSlowdown
        walkRunBlend = start.walkRunBlend
        longBody = start.longBody
        heightScale = start.heightScale
        halfSize = start.halfSize
        boxHeight = start.boxHeight
        isCombat = start.isCombat
        limits = start.limits
        facePoint = start.limits.facePoint
        yaw = NPCYawMath.yaw(fromHeading: start.placement.rotation.z)
        tilt = GroundTilt(pitch: start.tilt.x, roll: start.tilt.y)
        storedAngles = SIMD2(start.placement.rotation.x, start.placement.rotation.y)
        controller = WalkController(
            cameraPosition: start.placement.position + SIMD3(0, 0, start.capsule.eyeHeight),
            capsule: start.capsule, longBody: start.longBody,
            configuration: start.configuration
        )
        startTurn = .unchecked
        // A door at the start waits for the first step, which can report it.
        var emissions = NPCMoverEmissions()
        advancePastReachedWaypoints(crossesDoors: false, emissions: &emissions)
    }

    public mutating func advance(
        by frameTime: Float,
        world: NPCMovementWorld,
        neighbours: [NPCNeighbour] = [],
        testsDoorBox: Bool = false
    ) -> NPCMoverAdvanceOutcome {
        self.neighbours = neighbours
        defer { self.neighbours = [] }
        var emissions = NPCMoverEmissions()
        guard state == .moving || state == .awaitingRepath else {
            return NPCMoverAdvanceOutcome(emissions: emissions, isFinished: true)
        }
        if !playsStartClip {
            advancePastReachedWaypoints(emissions: &emissions)
        }
        guard waypointIndex < path.waypoints.count else {
            finish(.arrived, reason: .arrival, emissions: &emissions)
            return NPCMoverAdvanceOutcome(emissions: emissions, isFinished: true)
        }

        let feet = controller.feetPosition
        let sample = world.sampleWater(feet)
        movementSpeeds = world.movementSpeeds(actor)
        let water = swimSurface(sample)
        isSwimming = WalkReads(owner: self).playsSwim(against: water)
        followCurve()
        usesVelocityObstacles = world.usesVelocityObstacles(actor)
        if
            startTurn == .unchecked, !followsStaticPath,
            isFacedWalk && movesSideways || pathAheadMeetsActor(world: world)
        {
            startTurn = .done
        }
        let step = takeStep(frameTime: frameTime, world: world)
        let waypoint = path.waypoints[waypointIndex]
        var walked = false
        if hop != nil {
            continueHop(frameTime: frameTime)
        } else if world.hasGround(SIMD2(feet.x, feet.y)) {
            walked = true
            walk(
                toward: waypoint, pace: (step, frameTime), water: (sample, water), world: world
            )
        } else {
            glide(toward: waypoint, distance: step.speed * max(frameTime, 0))
        }
        updateTilt(frameTime: frameTime, world: world)
        emissions.landing = controller.takeLanding()
        emissions.drive = drive(of: step)
        collectCellHandoff(world: world, into: &emissions)
        if clipStep != nil {
            return NPCMoverAdvanceOutcome(emissions: emissions, isFinished: false)
        }
        advancePastReachedWaypoints(emissions: &emissions)
        judgePath(
            after: (walked, testsDoorBox), frameTime: frameTime, world: world,
            emissions: &emissions
        )
        return NPCMoverAdvanceOutcome(
            emissions: emissions,
            isFinished: state == .arrived || state == .gaveUp
        )
    }

    /// Turns the walker by this frame's step and chooses the turn at its goal.
    private mutating func takeStep(
        frameTime: Float, world: NPCMovementWorld
    ) -> NPCMoverStepPlan {
        let speed = raceRamp.speed
        let step = steeredStep(frameTime: frameTime, world: world)
        yaw = step.yaw
        if startMove == nil, clipStep == nil {
            turnAwayFromCharacters(frameTime: frameTime, wantedSpeed: step.speed)
            chooseEndMove(speed: speed, world: world)
        }
        gait = step.gait
        return step
    }

    /// A walker that a clip moves, or that waits, stands for its graph.
    private func drive(of step: NPCMoverStepPlan) -> NPCLocomotionDriveUpdate {
        let stands = clipStep != nil || startMove != nil
            || (awaitedDoor != nil || isAtLoadDoor) && step.speed == 0
        let reads = WalkReads(owner: self)
        return stands ? reads.stillDrive() : reads.walkingDrive(speed: step.speed)
    }

    private mutating func walk(
        toward waypoint: SIMD3<Float>,
        pace: (step: NPCMoverStepPlan, frameTime: Float),
        water: (sample: WaterReading?, swimSurface: Float?),
        world: NPCMovementWorld
    ) {
        lastStep = WalkStep(owner: self, waypoint: waypoint).walk(
            controller: &controller, pace: pace, water: water, world: world
        )
        noteTouchedBodies(world: world)
    }

    mutating func advancePastReachedWaypoints(
        crossesDoors: Bool = true, emissions: inout NPCMoverEmissions
    ) {
        while waypointIndex < path.waypoints.count, hop == nil {
            let waypoint = path.waypoints[waypointIndex]
            guard isReached(waypoint) else { break }
            if mustBrake() {
                brakesAtEnd = true
                break
            }
            startHopIfLedge()
            if
                let crossing = path.doorCrossings.first(where: {
                    $0.waypointIndex == waypointIndex
                })
            {
                guard crossesDoors, !waitsAtLoadDoors else { break }
                cross(crossing, emissions: &emissions)
            } else {
                waypointIndex += 1
            }
        }
    }

    mutating func finish(
        _ finalState: NPCMovementState,
        reason: NPCMovementSettleReason,
        emissions: inout NPCMoverEmissions
    ) {
        state = finalState
        gait = .walk
        emissions.drive = WalkReads(owner: self).stillDrive()
        emissions.persistence.append(persistence(reason: reason))
    }
}

extension NPCMover {
    /// Ends the path, leaves it, or minds what blocks it, after this frame's step.
    private mutating func judgePath(
        after step: (walked: Bool, testsDoorBox: Bool), frameTime: Float,
        world: NPCMovementWorld, emissions: inout NPCMoverEmissions
    ) {
        guard !isAtLoadDoor else { return }
        if waypointIndex >= path.waypoints.count {
            endPath(emissions: &emissions)
        } else if step.walked, thrown != .zero {
            // The stuck check goes before the test of the place after a fall.
            checkStuck(frameTime: frameTime, world: world, emissions: &emissions)
            thrown = .zero
        } else if
            hop == nil, !followsStaticPath,
            isOffPath || (step.walked && leavesNavmesh(frameTime: frameTime))
        {
            leavePath(world: world, emissions: &emissions)
        } else if hop == nil {
            mindBlocks(
                walked: step.walked, frameTime: frameTime, world: world, emissions: &emissions
            )
            if step.testsDoorBox, looksForDoors {
                emissions.doorTest = (true, nil)
                emissions.doorTest.order = testDoorBox(world: world, emissions: &emissions)
            }
        }
    }

    /// A static path has no avoidance and no stuck check, and a horse that tows a cart no
    /// avoidance: they push on into a body until the way is free.
    private mutating func mindBlocks(
        walked: Bool, frameTime: Float, world: NPCMovementWorld,
        emissions: inout NPCMoverEmissions
    ) {
        guard !followsStaticPath else { return }
        let isReplanned = !world.towsCart(actor)
            && avoidActors(frameTime: frameTime, world: world, emissions: &emissions)
        if walked, !isReplanned, state == .moving {
            checkStuck(frameTime: frameTime, world: world, emissions: &emissions)
        }
    }

    /// This frame's planned step, slowed for actors ahead and turned at the turn rate.
    mutating func steeredStep(
        frameTime: Float, world: NPCMovementWorld
    ) -> NPCMoverStepPlan {
        if let held = doorWaitStep(frameTime: frameTime, world: world) {
            return held
        }
        if let step = startMoveStep(frameTime: frameTime, world: world) {
            return step
        }
        let planned = stepPlan(frameTime: frameTime)
        let steered = steerByVelocityObstacles(
            speed: planned.speed, frameTime: frameTime, world: world
        )
        return NPCMoverStepPlan(
            speed: stairsSpeed(steered, atMost: planned.speed),
            gait: planned.gait, yaw: facing(planned.yaw, frameTime: frameTime)
        )
    }
}

extension NPCMovementWorld {
    /// A new path, or nil when none is found.
    func newPath(_ query: NavigationPathQuery) -> NavigationPath? {
        guard case let .path(replacement) = repath(query) else { return nil }
        return replacement
    }
}

extension NPCMover {
    /// Moves the walk controller one step toward a waypoint, with avoidance and water.
    struct WalkStep {
        let owner: NPCMover
        let waypoint: SIMD3<Float>

        /// A swimmer under water rises toward a waypoint above it, such as the swim-up point
        /// over the surface, at its move speed. It never dives toward one below.
        static func swimRise(
            toward height: Float,
            from feet: Float,
            speed: Float,
            dt: Float
        ) -> Float {
            guard dt > 0, speed > 0, height > feet else { return 0 }
            return min((height - feet) / dt, speed)
        }

        /// The shapes near `mover`, every other body included. A horse that tows a cart does
        /// not meet those on its carts.
        static func solidQuery(
            of mover: NPCMover, world: NPCMovementWorld
        ) -> WalkController.CollisionQuery {
            let blockers = world.towsCart(mover.actor)
                ? world.bodiesBlockingCart(of: mover.actor, among: mover.neighbours)
                : mover.neighbours
            return NPCAvoidance.solidBodies(
                blockers, feetHeight: mover.controller.feetPosition.z,
                query: world.collisionQuery(for: mover.actor)
            )
        }

        func walk(
            controller: inout WalkController,
            pace: (step: NPCMoverStepPlan, frameTime: Float),
            water: (sample: WaterReading?, swimSurface: Float?),
            world: NPCMovementWorld
        ) -> NPCMoveStepReadout {
            let (step, frameTime) = pace
            let race = world.waterPushRace(owner.actor)
            let maximumSpeed = WalkReads(owner: owner).currentSpeedLimit(
                isSwimming: water.swimSurface != nil, gait: step.gait
            )
            let query = Self.solidQuery(of: owner, world: world)
            let yaw = owner.yaw
            let clipVelocity = owner.clipStep.map { $0 / max(frameTime, .ulpOfOne) }
            controller.tilt = owner.tilt
            let body = owner.movementSpeeds.swimBody
            let before = controller.feetPosition
            var asked = NPCMoveStepReadout(speed: step.speed, yaw: yaw)
            controller.update(
                frameTime: frameTime,
                yaw: yaw,
                sampleGround: world.sampleGround,
                collisionQuery: query
            ) { state in
                var plan = LocomotionStepPlan()
                let remaining = SIMD2(
                    waypoint.x - state.feetPosition.x,
                    waypoint.y - state.feetPosition.y
                )
                let wanted = min(step.speed * state.dt, reach(remaining))
                plan.horizontalDisplacement = clipVelocity.map { $0 * state.dt }
                    ?? heading(remaining) * wanted
                asked.note(wanted: plan.horizontalDisplacement)
                plan.swimSurfaceHeight = water.swimSurface
                plan.swimBody = body
                // A water walker looks level, so it keeps its depth.
                let rise = body == .waterWalker ? 0 : Self.swimRise(
                    toward: waypoint.z, from: state.feetPosition.z, speed: step.speed,
                    dt: state.dt
                )
                plan.swimVerticalVelocity = SwimRule.wantedVertical(rise, body: body)
                plan.motionSource = wanted > 0 ? .configuredSpeed : .idle
                plan.applyCurrent(
                    water.sample, state: state, maximumSpeed: maximumSpeed, race: race
                )
                return plan
            }
            let feet = controller.feetPosition
            controller.raiseToLand(world.landHeight(SIMD2(feet.x, feet.y)))
            asked.hold = controller.lastHold
            return asked.moving(by: controller.feetPosition - before)
        }

        /// How far the walker may still go. It passes the points between two stops, and one
        /// with ramps slows before a stop and may cross it.
        private func reach(_ remaining: SIMD2<Float>) -> Float {
            owner.currentRamp == nil && owner.waypointIndex == owner.nextStop
                ? simd_length(remaining) : .greatestFiniteMagnitude
        }

        /// A walker moves only along its facing, unless it steers round another actor.
        private func heading(_ remaining: SIMD2<Float>) -> SIMD2<Float> {
            guard simd_length(remaining) > 0 || owner.brakesAtEnd else { return .zero }
            return owner.steeredHeading ?? owner.facedHeading
                ?? SIMD2(cosf(owner.yaw), sinf(owner.yaw))
        }
    }
}
