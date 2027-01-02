// Fixed-step player movement: capsule pose, gravity, terrain grounding, static
// mesh collide-and-slide, slope limit, and bounded step response.
// See docs/skyrim/physics/ground-and-water-contact.md.

public import OpenSkyFormatsESM
public import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

nonisolated public struct WalkController: Sendable {
    public typealias GroundSampler = (SIMD2<Float>) -> TerrainGroundSample?
    public typealias CollisionQuery = CapsuleWorldCollider.CandidateQuery
    /// Asked once per fixed step for that step's displacement.
    /// Nil leaves the controller on its own input-derived movement, which is
    /// what walk mode did before a behavior graph existed.
    public typealias StepPlanner = (LocomotionStepState) -> LocomotionStepPlan

    /// The world queries and the planner one fixed step runs against, bundled
    /// so the step signature stays inside the parameter cap.
    public struct StepWorld {
        public let sampleGround: GroundSampler
        public let collisionQuery: CollisionQuery
        public let plan: StepPlanner?
    }

    static let gravity = PhysicsStep.gravity
    static let maximumSlopeDegrees = PhysicsStep.maximumSlopeDegrees
    static let fixedTimeStep = PhysicsStep.fixedTimeStep
    public static let maximumFrameTime = PhysicsStep.maximumFrameTime
    /// How far below the feet the ground search looks while on the ground: 1 physics unit.
    public static let groundProbeDepth: Float = 69.99

    /// The upright capsule, or the measures of a long body.
    public private(set) var capsule: PlayerCapsule
    /// The three capsules of a body longer than it is tall; nil for an upright one.
    public private(set) var longBody: LongBodyShape?
    /// The lean of the body, which turns a long body's shape.
    public var tilt = GroundTilt()
    public private(set) var configuration: PlayerMovementConfiguration
    public internal(set) var feetPosition: SIMD3<Float>
    /// The body was put back at a border region after the last update.
    public private(set) var isHeldAtEdge = false
    /// What held the last fixed step back, or nil when it moved as planned.
    public internal(set) var lastHold: WalkHold?
    public internal(set) var verticalVelocity: Float = 0
    /// Horizontal speed from a trap or a push, units per second. It fades on the ground.
    public internal(set) var knockback = SIMD2<Float>()
    /// The velocity of a heavy moving body that carries or pushes the capsule this frame.
    public var carryVelocity = SIMD3<Float>()
    /// Another character's push, units per second, and the seconds it still lasts.
    public internal(set) var characterPush = SIMD2<Float>()
    public internal(set) var characterPushSeconds: Float = 0
    public internal(set) var isGrounded = false
    public internal(set) var hasUnresolvedPenetration = false
    /// True while the last step resolved in water deep enough to swim. Buoyancy
    /// replaces gravity there, and step support is suspended.
    public internal(set) var isSwimming = false
    /// The water carries the body: a swimmer, or a water walker, which walks on it.
    public internal(set) var isCarriedByWater = false
    /// The normal of the walkable ground the last step found; nil off the ground.
    public internal(set) var groundNormal: SIMD3<Float>?
    /// Where the body touched the step it climbed in the last move, nil when it climbed
    /// none. A long body's tilt reads its height (docs/skyrim/actors/actor-tilt.md).
    public internal(set) var stepContact: SIMD3<Float>?
    /// The MATT material of whatever the capsule is currently standing on:
    /// the terrain texture under the feet, or the material of the
    /// collision shape it rests against. Nil while airborne, and nil on a
    /// surface that names no material. This is the argument the footstep chain
    /// was missing — the impact table is keyed by it.
    public internal(set) var groundMaterial: FormID?
    private var accumulatedTime: Float = 0
    /// Seconds of one fixed step. A far NPC takes longer steps, so a walk that steps
    /// less often also runs fewer steps.
    public var stepTime = PhysicsStep.fixedTimeStep
    /// The feet one fixed step before `feetPosition`; drawing blends from here.
    var previousFeetPosition: SIMD3<Float>
    /// How far the clip turned the body in the last step, radians to the left.
    private var clipTurn: Float = 0
    /// The step contact that holds the feet up, which counts as ground.
    public var activeStepSupport: CapsuleStepSupport?
    /// The highest feet height of the current fall; nil on the ground and in water.
    var fallPeakZ: Float?
    /// The character's own horizontal velocity, which air control steers.
    var airVelocity = SIMD2<Float>()
    /// Controller updates since the last fixed step, which air control has not applied yet.
    var pendingAirUpdates = 0
    /// Seconds in the air at the highest point, and where a wedged character stands.
    var secondsWedged: Float = 0
    var wedgedAt: SIMD3<Float>?
    /// The ground under the feet came from the ground search, not from a contact.
    var isGroundedByProbe = false
    /// The velocity the last step planned, before an edge or a wall held it.
    public internal(set) var plannedVelocity = SIMD3<Float>()
    /// The last fall that ended on the ground and nobody took yet.
    public internal(set) var landing: WalkLanding?

    struct HorizontalMove: Sendable {
        let result: CapsuleMoveResult
        let support: CapsuleStepSupport?
    }

    public init(
        cameraPosition: SIMD3<Float>,
        capsule: PlayerCapsule = .standard,
        longBody: LongBodyShape? = nil,
        configuration: PlayerMovementConfiguration = .synthetic
    ) {
        self.capsule = capsule
        self.longBody = longBody
        self.configuration = configuration
        feetPosition = cameraPosition - SIMD3<Float>(0, 0, capsule.eyeHeight)
        previousFeetPosition = feetPosition
    }

    /// Takes the shape of a new body, such as a beast form's. The feet stay where they are.
    public mutating func resize(to shape: ActorBodyShape, from base: PlayerMovementConfiguration) {
        capsule = shape.capsule
        longBody = shape.longBody
        configuration = shape.configuration(from: base)
    }

    public mutating func reset(cameraPosition: SIMD3<Float>) {
        feetPosition = cameraPosition - SIMD3<Float>(0, 0, capsule.eyeHeight)
        previousFeetPosition = feetPosition
        verticalVelocity = 0
        isGrounded = false
        hasUnresolvedPenetration = false
        isSwimming = false
        isCarriedByWater = false
        groundNormal = nil
        groundMaterial = nil
        accumulatedTime = 0
        activeStepSupport = nil
        knockback = SIMD2<Float>()
        fallPeakZ = nil
        landing = nil
        airVelocity = SIMD2<Float>()
        pendingAirUpdates = 0
        secondsWedged = 0
        wedgedAt = nil
        isGroundedByProbe = false
        plannedVelocity = SIMD3<Float>()
    }

    /// Integrates look once per frame, then translation through fixed 120 Hz
    /// steps. Frame contribution clamps to 100 ms; stalls cannot teleport or
    /// inject an unbounded gravity impulse. Residual time carries forward.
    public mutating func update(
        camera: inout FreeFlyCamera,
        input: CameraInput,
        sampleGround: GroundSampler,
        collisionQuery: CollisionQuery = { _ in [] },
        plan: StepPlanner? = nil
    ) {
        camera.applyLook(lookRight: input.lookRight, lookUp: input.lookUp)
        let clampedTime = min(max(input.dt, 0), Self.maximumFrameTime)
        accumulatedTime += clampedTime
        countAirUpdates(frameTime: input.dt)
        isHeldAtEdge = false
        // `StepWorld` stores the two queries, which needs them escaping; the
        // callers' closures are not, and none of them outlives this call, so
        // they are lent rather than promoted.
        withoutActuallyEscaping(sampleGround) { ground in
            withoutActuallyEscaping(collisionQuery) { query in
                let world = StepWorld(
                    sampleGround: ground, collisionQuery: query, plan: plan
                )
                while accumulatedTime + Float.ulpOfOne >= stepTime {
                    previousFeetPosition = feetPosition
                    stepTrackingFall(yaw: camera.yaw, input: input, world: world)
                    camera.yaw += clipTurn
                    accumulatedTime -= stepTime
                }
            }
        }
        camera.position = cameraPosition
    }

    mutating func step(
        yaw: Float,
        input: CameraInput,
        dt: Float,
        world: StepWorld
    ) {
        let collisionQuery = world.collisionQuery
        let currentPosition = feetPosition
        let land = Self.withoutCeilings(world.sampleGround, head: feetPosition.z + capsule.height)
        let collider = collider(yaw: yaw)
        let contact = ContactWorld(
            collider: collider,
            sampleGround: Self.remembering(Self.supporting(collider.parts, on: land)),
            sampleLand: Self.remembering(land), collisionQuery: collisionQuery
        )
        let plan = world.plan?(LocomotionStepState(
            feetPosition: currentPosition,
            verticalVelocity: verticalVelocity,
            isGrounded: isGrounded,
            yaw: yaw,
            dt: dt,
            bodyHeight: capsule.height,
            noseUp: -tilt.pitch
        )) ?? Self.plan(input: input, yaw: yaw, dt: dt, configuration: configuration)

        clipTurn = plan.yawTurn
        let currentXY = SIMD2<Float>(currentPosition.x, currentPosition.y)
        var candidateXY = currentXY + airControlled(plan, dt: dt) * dt + pushStep(dt: dt)
        let planned = candidateXY
        plannedVelocity = SIMD3((planned - currentXY) / dt, verticalVelocity)
        wallOffSteepTerrain(&candidateXY, from: currentPosition, world: contact)
        lastHold = candidateXY != planned ? .steepTerrain : nil
        let horizontal = SIMD3<Float>(candidateXY - currentXY, 0)
        let horizontalMove = moveHorizontal(
            from: currentPosition,
            displacement: horizontal,
            collider: collider,
            collisionQuery: collisionQuery
        )
        let horizontalResult = horizontalMove.result
        if horizontalMove.support == nil {
            noteWallHold(horizontalResult, start: currentPosition, desired: horizontal)
        }
        stopAirVelocity(against: horizontalResult.contacts)
        feetPosition = horizontalResult.position
        activeStepSupport = plan.isSwimming || verticalVelocity > 0 ? nil : horizontalMove.support
        hasUnresolvedPenetration = horizontalResult.hasUnresolvedPenetration

        if let impulse = plan.jumpImpulse, impulse > 0 {
            verticalVelocity = impulse
            isGrounded = false
            groundNormal = nil
            groundMaterial = nil
            activeStepSupport = nil
        }
        isCarriedByWater = plan.isSwimming
        isSwimming = plan.isSwimming && plan.swimBody != .waterWalker
        if let surface = plan.swimSurfaceHeight {
            swim(plan, surface: surface, dt: dt, world: contact)
            return
        }
        resolveVerticalMovement(
            dt: dt,
            slopeDrop: groundSlopeDrop(moved: feetPosition - currentPosition),
            world: contact
        )
    }
}

nonisolated extension WalkController {
    /// Names the wall that held a move no edge or steep terrain held.
    private mutating func noteWallHold(
        _ result: CapsuleMoveResult, start: SIMD3<Float>, desired: SIMD3<Float>
    ) {
        guard lastHold == nil, isHorizontallyBlocked(result, start: start, desired: desired)
        else { return }
        // The floor under the feet is a contact too; a wall's normal is mostly level.
        let wall = result.contacts.filter { abs($0.normal.z) < 0.7 }
        lastHold = .shape(wall.max { $0.depth < $1.depth }?.reference)
    }

    /// Walk mode's own displacement with no planner: level input at walk or run speed.
    /// Only one of this and the bridge runs, so movement cannot double.
    private static func plan(
        input: CameraInput,
        yaw: Float,
        dt: Float,
        configuration: PlayerMovementConfiguration
    ) -> LocomotionStepPlan {
        let forward = SIMD2<Float>(cosf(yaw), sinf(yaw))
        let right = SIMD2<Float>(sinf(yaw), -cosf(yaw))
        var direction = forward * input.moveForward + right * input.moveRight
        let magnitude = simd_length(direction)
        if magnitude > 1 {
            direction /= magnitude
        }
        let gait: LocomotionGait = input.isRunning ? .run : .walk
        let local = SIMD2(input.moveRight, input.moveForward)
        let speed = (input.isRunning ? configuration.runSpeed.value : configuration.walkSpeed.value)
            * configuration.directionShare(of: gait, along: local)
        var plan = LocomotionStepPlan()
        plan.horizontalDisplacement = direction * speed * dt
        plan.motionSource = direction == SIMD2<Float>() ? .idle : .configuredSpeed
        return plan
    }

    /// Undoes a move that left the border regions. The body keeps its speed and support.
    public mutating func putBack(to place: SIMD3<Float>) {
        feetPosition = place
        previousFeetPosition = place
        isHeldAtEdge = true
        lastHold = .edge
    }

    /// Where to draw the feet: between the last two steps, by the time left
    /// over. A display frame rarely holds a whole number of steps, so drawing
    /// the last step alone makes the view jump by a step now and then.
    public var drawnFeetPosition: SIMD3<Float> {
        let blend = min(max(accumulatedTime / stepTime, 0), 1)
        return simd_mix(previousFeetPosition, feetPosition, SIMD3(repeating: blend))
    }

    public var cameraPosition: SIMD3<Float> {
        feetPosition + SIMD3<Float>(0, 0, capsule.eyeHeight)
    }

    public var drawnCameraPosition: SIMD3<Float> {
        drawnFeetPosition + SIMD3<Float>(0, 0, capsule.eyeHeight)
    }
}
