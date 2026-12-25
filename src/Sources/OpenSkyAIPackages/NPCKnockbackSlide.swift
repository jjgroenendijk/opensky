// A standing actor that a trap or `PushActorAway` knocked back, or that a current carries.
// It slides on its own capsule, with the player's knockback rule, until the push fades
// (docs/skyrim/physics/traps.md#impulses-and-pushback).

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
public import OpenSkyPlayer
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

public struct NPCKnockbackSlide {
    /// Below this horizontal speed, units per second, a grounded slide is over.
    static let settleSpeed: Float = 5
    /// The longest a slide runs, seconds, so an actor stuck in the air still settles.
    static let maximumDuration: Float = 3

    public let actor: ReferenceKey
    public let formID: FormID
    public let scale: Float
    /// The scale its speeds follow, the actor's height included.
    private let bodyScale: Float
    /// Where the current cell build draws the actor, which the draw delta starts from.
    public internal(set) var authoredPlacement: PlacedReference.Placement
    /// The tilt pitch and roll the actor held when it started; a turn does not change it.
    public let heldTilt: SIMD2<Float>
    /// The stored X and Y angles, which a slide keeps.
    public let storedAngles: SIMD2<Float>
    public let yaw: Float
    public private(set) var controller: WalkController
    private var elapsed: Float = 0

    public init(
        start: NPCFaceStart,
        feetPosition: SIMD3<Float>,
        yaw: Float,
        configuration: PlayerMovementConfiguration,
        shape: ActorBodyShape? = nil,
        drawnPlacement: PlacedReference.Placement? = nil
    ) {
        actor = start.actor
        formID = start.formID
        scale = start.scale
        bodyScale = shape?.scale ?? start.scale
        authoredPlacement = drawnPlacement ?? start.drawnPlacement
        heldTilt = start.tilt
        storedAngles = SIMD2(start.placement.rotation.x, start.placement.rotation.y)
        self.yaw = yaw
        let capsule = shape?.capsule ?? .standard
        controller = WalkController(
            cameraPosition: feetPosition + SIMD3(0, 0, capsule.eyeHeight),
            capsule: capsule,
            longBody: shape?.longBody,
            configuration: shape?.configuration(from: configuration) ?? configuration
        )
    }

    public mutating func knock(_ velocity: SIMD3<Float>) {
        controller.knock(velocity)
        elapsed = 0
    }

    mutating func takeCharacterPush(_ velocity: SIMD2<Float>) {
        controller.takeCharacterPush(velocity)
        elapsed = 0
    }

    mutating func takeLanding() -> WalkLanding? {
        controller.takeLanding()
    }

    /// Slides one frame. Returns true once the push has faded on the ground or in still
    /// water. A current that pushes the actor keeps the slide alive.
    mutating func advance(by frameTime: Float, world: NPCMovementWorld) -> Bool {
        let water = NPCStillWater(
            of: (actor, bodyScale), at: controller.feetPosition,
            configuration: controller.configuration, world: world
        )
        let wasSwimming = controller.isCarriedByWater
        var isAdrift = false
        controller.update(
            frameTime: frameTime,
            yaw: yaw,
            sampleGround: world.sampleGround,
            collisionQuery: world.collisionQuery(for: actor)
        ) { state in
            let plan = water.plan(at: state, wasSwimming: wasSwimming)
            isAdrift = plan.waterPush != .zero
            return plan
        }
        let feet = controller.feetPosition
        controller.raiseToLand(world.landHeight(SIMD2(feet.x, feet.y)))
        elapsed = isAdrift ? 0 : elapsed + max(frameTime, 0)
        let faded = !isAdrift && (controller.isGrounded || controller.isCarriedByWater)
            && simd_length(controller.knockback) < Self.settleSpeed
            && controller.characterPushSeconds <= 0
        return faded || elapsed >= Self.maximumDuration
    }

    public var transform: ReferenceTransformOverride {
        transform(at: controller.feetPosition)
    }

    private func transform(at feet: SIMD3<Float>) -> ReferenceTransformOverride {
        ReferenceTransformOverride(
            position: feet,
            rotation: SIMD3(
                storedAngles.x, storedAngles.y,
                NPCYawMath.heading(fromYaw: yaw)
            ),
            scale: scale, tilt: heldTilt
        )
    }

    public var instanceDelta: float4x4 {
        NPCDrawDelta.from(
            drawn: authoredPlacement, to: transform(at: controller.drawnFeetPosition),
            scale: scale
        )
    }

    public var readout: NPCMovementReadout {
        readout(as: .knockedBack)
    }

    /// The same readout with another state, for the rest a faded slide leaves.
    func readout(as state: NPCMovementState) -> NPCMovementReadout {
        NPCMovementReadout(
            actor: actor, state: state, feetPosition: controller.feetPosition, yaw: yaw,
            waypointIndex: 0, waypointCount: 0, gait: .walk, repathCount: 0
        )
    }

    public func persistence(reason: NPCMovementSettleReason) -> NPCMovementPersistence {
        NPCMovementPersistence(actor: actor, transform: transform, cell: nil, reason: reason)
    }
}
