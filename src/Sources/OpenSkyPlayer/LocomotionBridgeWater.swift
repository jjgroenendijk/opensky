// The player in water: the push a current adds to one step
// (docs/skyrim/physics/water-physics.md#actors-in-a-current), and the swim rule
// (docs/skyrim/physics/ground-and-water-contact.md#water).

import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

nonisolated extension LocomotionStepPlan {
    /// Adds the current's push to this plan, when the feet are under the surface.
    public mutating func applyCurrent(
        _ water: WaterReading?, state: LocomotionStepState,
        configuration: PlayerMovementConfiguration, race: WaterPushRace
    ) {
        guard let water, water.surface > state.feetPosition.z, state.dt > 0 else { return }
        self.water = water
        let swimming = isSwimming
        let push = WaterCurrentPush.velocity(
            current: water.current,
            actor: WaterPushActor(
                ownVelocity: horizontalDisplacement / state.dt,
                verticalVelocity: state.verticalVelocity, isSwimming: swimming,
                maximumSpeed: swimming
                    ? configuration.swimSpeed.value : configuration.runSpeed.value,
                race: race
            )
        )
        waterPush = push
        horizontalDisplacement += SIMD2(push.x, push.y) * state.dt
        if swimming {
            swimVerticalVelocity += push.z
        }
    }
}

nonisolated extension LocomotionStepPlan {
    /// The swimming state turns the forward input about the sideways axis by the look
    /// pitch, positive up (docs/skyrim/physics/ground-and-water-contact.md#swimming-depth).
    public mutating func turnSwimInput(yaw: Float, pitch: Float, dt: Float) {
        guard dt > 0 else { return }
        let forward = SIMD2<Float>(cosf(yaw), sinf(yaw))
        let along = simd_dot(horizontalDisplacement, forward)
        let turned = SwimRule.pitched(forwardSpeed: along / dt, pitch: pitch)
        horizontalDisplacement += forward * along * (turned.share - 1)
        swimVerticalVelocity += turned.vertical
    }
}

nonisolated extension LocomotionBridge {
    /// The water surface to swim against, or nil to stay on land (`SwimRule.swims`).
    func swimSurface(
        _ water: WaterReading?, at state: LocomotionStepState, wasSwimming: Bool
    ) -> Float? {
        guard let surface = water?.surface, surface.isFinite else { return nil }
        let contact = SwimContact(
            submersion: SwimRule.submersion(
                surface: surface, feetHeight: state.feetPosition.z, bodyHeight: state.bodyHeight
            ),
            wasSwimming: wasSwimming,
            hasGroundBelow: state.isGrounded,
            riseSpeed: state.verticalVelocity
        )
        return SwimRule.swims(contact, body: movement.swimBody) ? surface : nil
    }

    /// Whether the player swims against `surface` with a swim animation.
    func playsSwim(against surface: Float?, at state: LocomotionStepState) -> Bool {
        guard let surface else { return false }
        return SwimRule.playsSwim(
            submersion: SwimRule.submersion(
                surface: surface, feetHeight: state.feetPosition.z, bodyHeight: state.bodyHeight
            ),
            body: movement.swimBody
        )
    }

    /// Adds what the water does to a step: the look pitch turns a swimmer's motion, a
    /// current pushes it, and its body limits it. A clip's motion first follows the lean of
    /// a race that tilts, which turns about the same axis.
    func meetWater(
        _ plan: inout LocomotionStepPlan, water: WaterReading?, at state: LocomotionStepState
    ) {
        if plan.isSwimming {
            let lean = plan.motionSource == .rootMotion ? state.noseUp : 0
            plan.turnSwimInput(
                yaw: state.yaw, pitch: actorState.cameraPitch + lean, dt: state.dt
            )
        }
        plan.applyCurrent(water, state: state, configuration: configuration, race: waterPushRace)
        plan.swimBody = movement.swimBody
        plan.holdsRestDepth = isPlayerGraph && plan.isSwimming
        plan.swimVerticalVelocity = SwimRule.wantedVertical(
            plan.swimVerticalVelocity, body: plan.swimBody
        )
    }

    /// A swimmer that asks for a sprint does not jump.
    private var asksForSprint: Bool {
        intent.sprint && isSprintAllowed && intent.moveForward > 0
    }

    /// The takeoff of a jump out of the water, twice as high as on land, or nil under water.
    func swimJumpImpulse(state: LocomotionStepState, surface: Float) -> Float? {
        let submersion = SwimRule.submersion(
            surface: surface, feetHeight: state.feetPosition.z, bodyHeight: state.bodyHeight
        )
        let depth = surface - state.feetPosition.z
        guard
            !asksForSprint,
            SwimRule.canJumpOut(
                submersion: submersion, depth: depth, body: movement.swimBody
            )
        else { return nil }
        return takeoffSpeed * SwimRule.surfaceJumpHeightScale.squareRoot()
    }
}
