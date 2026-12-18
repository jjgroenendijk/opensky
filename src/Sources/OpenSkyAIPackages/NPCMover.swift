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
    nonisolated static let stuckTimeout: Float = 2
    nonisolated static let progressTolerance: Float = 1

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
    /// False until the first tilt, which applies at once.
    var hasTilted = false
    public var gait: LocomotionGait = .walk
    public var state: NPCMovementState = .moving
    public var repathCount = 0
    /// The newest walk step: what it asked for and how far the body moved.
    public var lastStep: NPCMoveStepReadout?
    var secondsWithoutProgress: Float = 0
    /// Seconds the walker has pushed against another actor's body without moving.
    var secondsBlockedByActors: Float = 0
    /// The race has flags 2 `0x1` and the game's velocity-obstacle switch is on.
    var usesVelocityObstacles = false
    /// This step's heading from the velocity-obstacle steering, nil to follow the path.
    var steeredHeading: SIMD2<Float>?
    /// The standing actors the current path was planned round.
    var avoidedActors: Set<ReferenceKey> = []
    var bestWaypointDistance: Float = .greatestFiniteMagnitude
    /// The trigger volumes the walker stands in. An actor that stops inside stays an
    /// occupant, so the runtime keeps the set for its next walk.
    var occupiedTriggers: Set<ReferenceKey> = []
    public var currentCell: CellSceneLocation?
    /// Where `currentCell` was last looked up.
    var cellCheckedAt: SIMD3<Float>?
    public let followsStaticPath: Bool
    let opensDoors: Bool
    let avoidsRoads: Bool
    let water: NavigationWaterAccess
    let doors: NavigationDoorRules
    let targetInterior: FormID?
    public internal(set) var preferredGait: LocomotionGait?
    let runSlowdown: FollowSettings?
    var walkRunBlend: Float?
    let longBody: LongBodyShape?
    let heightScale: Float
    /// Started by a fighter, so no other fighter takes its slot.
    let isCombat: Bool
    /// This step's movement type speeds and their adjustments.
    var movementSpeeds = ActorMovementSpeeds()
    /// The other actors near this one for the step in progress.
    private(set) var neighbours: [NPCNeighbour] = []
    /// The jump across a ledge link in progress.
    public internal(set) var hop: NPCLedgeHop?
    public private(set) var isSwimming = false
    /// The steering along a static path's curve, nil for a navmesh walk.
    var curve: StaticCurveFollower?
    /// This step's direction from `curve`.
    var curveDirection: SIMD2<Float>?
    /// A static walker turns in place at its start until it faces its way.
    var startTurn: NPCStartTurn = .done
    /// The turn away from a character an end touched.
    var turnAway: NPCTurnAway?

    /// `drawnPlacement` is where the cell build drew the actor, when that is not
    /// where it starts: an actor parked since the last build of its cell.
    public init(start: NPCMoveStart, drawnPlacement: PlacedReference.Placement? = nil) {
        actor = start.actor
        formID = start.formID
        scale = start.scale
        capsule = start.capsule
        authoredPlacement = drawnPlacement ?? start.placement
        configuration = start.configuration
        path = start.path
        followsStaticPath = start.followsStaticPath
        opensDoors = start.opensDoors
        avoidsRoads = start.avoidsRoads
        water = start.water
        doors = start.doors
        targetInterior = start.targetInterior
        preferredGait = start.gait
        runSlowdown = start.runSlowdown
        walkRunBlend = start.walkRunBlend
        longBody = start.longBody
        heightScale = start.heightScale
        isCombat = start.isCombat
        yaw = NPCYawMath.yaw(fromHeading: start.placement.rotation.z)
        controller = WalkController(
            cameraPosition: start.placement.position + SIMD3(0, 0, start.capsule.eyeHeight),
            capsule: start.capsule,
            configuration: start.configuration
        )
        if followsStaticPath {
            curve = StaticCurveFollower(
                points: path.waypoints.map { SIMD2($0.x, $0.y) },
                radius: longBody?.endRadius ?? capsule.radius
            )
        }
        startTurn = .unchecked
        advancePastReachedWaypoints()
    }

    public mutating func advance(
        by frameTime: Float,
        world: NPCMovementWorld,
        neighbours: [NPCNeighbour] = []
    ) -> NPCMoverAdvanceOutcome {
        self.neighbours = neighbours
        defer { self.neighbours = [] }
        var emissions = NPCMoverEmissions()
        guard state == .moving || state == .awaitingRepath else {
            return NPCMoverAdvanceOutcome(emissions: emissions, isFinished: true)
        }
        advancePastReachedWaypoints()
        guard waypointIndex < path.waypoints.count else {
            finish(.arrived, reason: .arrival, emissions: &emissions)
            return NPCMoverAdvanceOutcome(emissions: emissions, isFinished: true)
        }

        let feet = controller.feetPosition
        let sample = world.sampleWater(feet)
        movementSpeeds = world.movementSpeeds(actor)
        let water = movementSpeeds.walksOnWater ? nil : swimSurface(sample)
        isSwimming = water != nil
        followCurve()
        usesVelocityObstacles = world.usesVelocityObstacles(actor)
        if startTurn == .unchecked, !followsStaticPath, pathAheadMeetsActor(world: world) {
            startTurn = .done
        }
        let step = steeredStep(frameTime: frameTime, world: world)
        yaw = step.yaw
        turnAwayFromCharacters(frameTime: frameTime, wantedSpeed: step.speed)
        gait = step.gait
        let waypoint = path.waypoints[waypointIndex]
        if hop != nil {
            continueHop(frameTime: frameTime)
        } else if world.hasGround(SIMD2(feet.x, feet.y)) {
            walk(
                toward: waypoint, pace: (step, frameTime), water: (sample, water), world: world
            )
        } else {
            glide(toward: waypoint, distance: step.speed * max(frameTime, 0))
        }
        updateTilt()
        emissions.landing = controller.takeLanding()
        emissions.drive = WalkReads(owner: self).walkingDrive()
        collectTriggerEdges(world: world, into: &emissions)
        collectCellHandoff(world: world, into: &emissions)
        advancePastReachedWaypoints(emissions: &emissions)
        if waypointIndex >= path.waypoints.count {
            finish(.arrived, reason: .arrival, emissions: &emissions)
        } else if hop == nil {
            // A horse that tows a cart waits behind a body instead. A static path has no
            // avoidance and no stuck rule: it pushes on until the way is free.
            if !followsStaticPath, !world.towsCart(actor) {
                avoidActors(frameTime: frameTime, world: world, emissions: &emissions)
            }
            if state == .moving, !followsStaticPath {
                recoverIfStuck(frameTime: frameTime, world: world, emissions: &emissions)
            }
        }
        return NPCMoverAdvanceOutcome(
            emissions: emissions,
            isFinished: state == .arrived || state == .gaveUp
        )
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
    }

    /// Leans a tilting race toward the ground under it: at once when placed, then part of
    /// the way each step.
    mutating func updateTilt() {
        let speeds = movementSpeeds
        guard
            speeds.tiltsFrontBack || speeds.tiltsLeftRight,
            let normal = controller.groundNormal
        else { return }
        let target = GroundTilt.target(
            normal: normal, yaw: yaw, frontBack: speeds.tiltsFrontBack,
            leftRight: speeds.tiltsLeftRight
        )
        if hasTilted {
            tilt.approach(target)
        } else {
            tilt = target
            hasTilted = true
        }
    }

    private mutating func advancePastReachedWaypoints() {
        var emissions = NPCMoverEmissions()
        advancePastReachedWaypoints(emissions: &emissions)
    }

    mutating func advancePastReachedWaypoints(
        emissions: inout NPCMoverEmissions
    ) {
        while waypointIndex < path.waypoints.count, hop == nil {
            let waypoint = path.waypoints[waypointIndex]
            guard isReached(waypoint) else { break }
            startHopIfLedge()
            if
                let crossing = path.doorCrossings.first(where: {
                    $0.waypointIndex == waypointIndex
                })
            {
                emissions.doors.append((actor, crossing.door))
                if path.waypoints.indices.contains(waypointIndex + 1) {
                    controller.reset(
                        cameraPosition: path.waypoints[waypointIndex + 1]
                            + SIMD3(0, 0, capsule.eyeHeight)
                    )
                    waypointIndex += 1
                }
            }
            waypointIndex += 1
            bestWaypointDistance = .greatestFiniteMagnitude
            secondsWithoutProgress = 0
        }
    }

    private mutating func recoverIfStuck(
        frameTime: Float,
        world: NPCMovementWorld,
        emissions: inout NPCMoverEmissions
    ) {
        let distance = simd_distance(controller.feetPosition, path.waypoints[waypointIndex])
        // A walker that asks for no move, such as a towing horse that waits, is not stuck.
        let isWaiting = lastStep.map { simd_length($0.wanted) == 0 } ?? false
        if isWaiting || distance + NPCMover.progressTolerance < bestWaypointDistance {
            bestWaypointDistance = distance
            secondsWithoutProgress = 0
            return
        }
        secondsWithoutProgress += max(frameTime, 0)
        guard secondsWithoutProgress >= NPCMover.stuckTimeout else { return }
        guard repathCount == 0 else {
            finish(.gaveUp, reason: .giveUp, emissions: &emissions)
            return
        }
        repathCount = 1
        let zone = NPCActorAvoidance.stuckZone(
            feet: controller.feetPosition, toward: path.waypoints[waypointIndex],
            radius: capsule.radius
        )
        guard replacePath(avoiding: zone.map { [$0] } ?? [], world: world, emissions: &emissions)
        else {
            finish(.gaveUp, reason: .giveUp, emissions: &emissions)
            return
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
    /// This frame's planned step, slowed for actors ahead and turned at the turn rate.
    mutating func steeredStep(
        frameTime: Float, world: NPCMovementWorld
    ) -> NPCMoverStepPlan {
        let planned = stepPlan(frameTime: frameTime)
        return NPCMoverStepPlan(
            speed: steerByVelocityObstacles(
                speed: planned.speed, frameTime: frameTime, world: world
            ),
            gait: planned.gait, yaw: facing(planned.yaw, frameTime: frameTime)
        )
    }

    private mutating func collectTriggerEdges(
        world: NPCMovementWorld,
        into emissions: inout NPCMoverEmissions
    ) {
        let current = world.triggers(around: capsule, feet: controller.feetPosition)
        emissions.noteTriggers(
            entered: current.subtracting(occupiedTriggers),
            left: occupiedTriggers.subtracting(current), by: actor
        )
        occupiedTriggers = current
    }
}

extension NPCMoverEmissions {
    /// The trigger edges one actor crossed, entered ones first, each set sorted.
    mutating func noteTriggers(
        entered: Set<ReferenceKey>, left: Set<ReferenceKey>, by actor: ReferenceKey
    ) {
        triggers += entered.sorted().map {
            TriggerTransitionEvent(reference: $0, phase: .enter, actor: actor)
        }
        triggers += left.sorted().map {
            TriggerTransitionEvent(reference: $0, phase: .leave, actor: actor)
        }
    }
}

/// What a mover's path request allows.
nonisolated struct NPCPathOptions: Equatable, Sendable {
    var opensDoors: Bool
    var avoidsRoads: Bool
    var water: NavigationWaterAccess
    var doors: NavigationDoorRules
    var avoidZones: [NavigationAvoidZone]
    var targetInterior: FormID?
}

extension NPCMovementWorld {
    /// A new path to `target`, or nil when none is found.
    func newPath(
        from start: SIMD3<Float>, to target: SIMD3<Float>, radius: Float, options: NPCPathOptions
    ) -> NavigationPath? {
        var query = NavigationPathQuery(start: start, target: target, capsuleRadius: radius)
        query.opensDoors = options.opensDoors
        query.avoidsPreferred = options.avoidsRoads
        query.water = options.water
        query.doors = options.doors
        query.avoidZones = options.avoidZones
        query.targetInterior = options.targetInterior
        let result = repath(query)
        guard case let .path(replacement) = result else { return nil }
        return replacement
    }

    /// The trigger volumes the capsule stands in.
    func triggers(around capsule: PlayerCapsule, feet: SIMD3<Float>) -> Set<ReferenceKey> {
        triggersAt(PlayerCapsuleState(capsule: capsule, feetPosition: feet))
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

        /// A water walker stands on the water's surface where it lies above the ground.
        static func ground(
            of body: SwimBody, at feetHeight: Float, in world: NPCMovementWorld
        ) -> WalkController.GroundSampler {
            guard body == .waterWalker else { return world.sampleGround }
            return WalkController.waterWalkerGround(world.sampleGround) { position in
                world.sampleWater(SIMD3(position, feetHeight))?.surface
            }
        }

        func walk(
            controller: inout WalkController,
            pace: (step: NPCMoverStepPlan, frameTime: Float),
            water: (sample: WaterReading?, swimSurface: Float?),
            world: NPCMovementWorld
        ) -> NPCMoveStepReadout {
            let (step, frameTime) = pace
            let race = world.waterPushRace(owner.actor)
            let configuration = owner.configuration
            let ownQuery = world.collisionQuery(for: owner.actor)
            // Every body is solid. A horse that tows a cart does not meet those on its carts.
            let tows = world.towsCart(owner.actor)
            let blockers = tows
                ? world.bodiesBlockingCart(of: owner.actor, among: owner.neighbours)
                : owner.neighbours
            let query = NPCAvoidance.solidBodies(
                blockers, feetHeight: controller.feetPosition.z, query: ownQuery
            )
            let (longBody, yaw) = (owner.longBody, owner.yaw)
            let body = owner.movementSpeeds.swimBody
            let groundSampler = Self.ground(of: body, at: controller.feetPosition.z, in: world)
            let before = controller.feetPosition
            var asked = NPCMoveStepReadout(speed: step.speed, yaw: yaw)
            controller.update(
                frameTime: frameTime,
                yaw: yaw,
                sampleGround: groundSampler,
                collisionQuery: query
            ) { state in
                var plan = LocomotionStepPlan()
                let remaining = SIMD2(
                    waypoint.x - state.feetPosition.x,
                    waypoint.y - state.feetPosition.y
                )
                let heading = heading(
                    remaining, from: SIMD2(state.feetPosition.x, state.feetPosition.y),
                    blockers: tows ? blockers : nil
                )
                let wanted = heading == nil
                    ? 0 : min(step.speed * state.dt, reach(remaining, from: state.feetPosition))
                plan.horizontalDisplacement = (heading.map { facing(or: $0) } ?? .zero) * wanted
                asked.note(wanted: plan.horizontalDisplacement)
                if let longBody {
                    let push = longBody.largestPush(
                        pose: (state.feetPosition, yaw), displacement: plan.horizontalDisplacement,
                        ground: { groundSampler($0)?.height }, query: query
                    )
                    asked.note(push)
                    plan.horizontalDisplacement += push.added
                }
                plan.swimSurfaceHeight = water.swimSurface
                plan.swimVerticalVelocity = SwimRule.wantedVertical(
                    Self.swimRise(
                        toward: waypoint.z, from: state.feetPosition.z, speed: step.speed,
                        dt: state.dt
                    ),
                    body: body
                )
                plan.motionSource = wanted > 0 ? .configuredSpeed : .idle
                plan.applyCurrent(
                    water.sample, state: state, configuration: configuration, race: race
                )
                return plan
            }
            asked.hold = controller.lastHold
            return asked.moving(by: controller.feetPosition - before)
        }

        /// How far the walker may still go: to the waypoint, or for a static walker, which
        /// steers past its points, to the end of the curve.
        private func reach(_ remaining: SIMD2<Float>, from feet: SIMD3<Float>) -> Float {
            guard owner.followsStaticPath, let last = owner.path.waypoints.last else {
                return simd_length(remaining)
            }
            return simd_distance(SIMD2(last.x, last.y), SIMD2(feet.x, feet.y))
        }

        /// A static walker moves only along its facing, so a horse cannot step sideways.
        private func facing(or heading: SIMD2<Float>) -> SIMD2<Float> {
            guard owner.followsStaticPath, simd_length(heading) > 0 else { return heading }
            return SIMD2(cosf(owner.yaw), sinf(owner.yaw))
        }

        /// The walk direction toward `remaining`, or nil while a horse that tows a cart
        /// waits behind one of `blockers`.
        private func heading(
            _ remaining: SIMD2<Float>, from feet: SIMD2<Float>, blockers: [NPCNeighbour]?
        ) -> SIMD2<Float>? {
            guard simd_length(remaining) > 0 else { return .zero }
            if let steered = owner.steeredHeading {
                return steered
            }
            guard let blockers else { return simd_normalize(remaining) }
            let held = NPCAvoidance.blocksTow(
                direction: remaining, from: feet, radius: owner.capsule.radius,
                neighbours: blockers
            )
            return held ? nil : simd_normalize(remaining)
        }
    }
}
