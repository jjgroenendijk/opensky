// A current carries an actor that stands or swims in place, by the rule that pushes a walker
// (docs/skyrim/physics/water-physics.md#actors-in-a-current).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

/// The water at an actor that asks for no movement of its own.
struct NPCStillWater {
    let reading: WaterReading?
    let configuration: PlayerMovementConfiguration
    let race: WaterPushRace
    let speeds: ActorMovementSpeeds
    let scale: Float

    init(
        of actor: (key: ReferenceKey, scale: Float), at feet: SIMD3<Float>,
        configuration: PlayerMovementConfiguration, world: NPCMovementWorld
    ) {
        reading = world.sampleWater(feet)
        self.configuration = configuration
        race = world.waterPushRace(actor.key)
        speeds = world.movementSpeeds(actor.key)
        scale = actor.scale
    }

    /// The step the water alone gives: the actor swims where it is deep, and the current
    /// pushes it.
    func plan(at state: LocomotionStepState, wasSwimming: Bool) -> LocomotionStepPlan {
        var plan = LocomotionStepPlan()
        let swimBody = speeds.swimBody
        plan.swimBody = swimBody
        if let surface = reading?.surface, surface.isFinite {
            let contact = SwimContact(
                submersion: SwimRule.submersion(
                    surface: surface, feetHeight: state.feetPosition.z,
                    bodyHeight: state.bodyHeight
                ),
                wasSwimming: wasSwimming, hasGroundBelow: state.isGrounded,
                riseSpeed: state.verticalVelocity
            )
            plan.swimSurfaceHeight = SwimRule.swims(contact, body: swimBody) ? surface : nil
        }
        plan.applyCurrent(
            reading, state: state,
            maximumSpeed: configuration.forwardRunSpeed(
                isSwimming: plan.isSwimming, isSneaking: false, speeds: speeds, scale: scale
            ),
            race: race
        )
        return plan
    }
}

extension NPCMovementRuntime {
    /// Lets the current carry a standing actor, on a slide of its own body `shape`, when it
    /// pushes the actor where it stands. False for an actor that moves another way, and
    /// where no current pushes it.
    @discardableResult
    public mutating func drift(
        _ start: NPCFaceStart, shape: ActorBodyShape,
        configuration: PlayerMovementConfiguration, world: NPCMovementWorld
    ) -> Bool {
        let actor = start.actor
        guard ridden[actor] == nil, movers[actor] == nil, slides[actor] == nil else {
            return false
        }
        let settled = facings[actor]?.readout ?? parked[actor]?.readout
        let feet = settled?.feetPosition ?? start.placement.position
        let water = NPCStillWater(
            of: (actor, shape.scale), at: feet,
            configuration: shape.configuration(from: configuration), world: world
        )
        let still = LocomotionStepState(
            feetPosition: feet, verticalVelocity: 0, isGrounded: true, yaw: 0,
            dt: PhysicsStep.fixedTimeStep, bodyHeight: shape.capsule.height
        )
        guard water.plan(at: still, wasSwimming: false).waterPush != .zero else { return false }
        beginSlide(start, configuration: configuration, shape: shape)
        return true
    }

    /// Moves a standing actor from its rest onto a slide. Without a `shape` it slides on
    /// the human capsule.
    mutating func beginSlide(
        _ start: NPCFaceStart, configuration: PlayerMovementConfiguration,
        shape: ActorBodyShape? = nil
    ) {
        let actor = start.actor
        let settled = facings[actor]?.readout ?? parked[actor]?.readout
        let drawn = drawnPlacement(of: actor)
        facings[actor] = nil
        parked[actor] = nil
        slides[actor] = NPCKnockbackSlide(
            start: start,
            feetPosition: settled?.feetPosition ?? start.placement.position,
            yaw: settled?.yaw ?? NPCYawMath.yaw(fromHeading: start.placement.rotation.z),
            configuration: configuration,
            shape: shape,
            drawnPlacement: drawn
        )
    }
}
