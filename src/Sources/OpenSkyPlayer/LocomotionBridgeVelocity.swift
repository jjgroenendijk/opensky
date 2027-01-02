// The velocity one step moves the actor at, from the wish of its input.

import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

nonisolated extension LocomotionBridge {
    /// Moves the velocity toward `wished`, which is in the world, and keeps the graph event
    /// that holds or releases the blend of the movement directions.
    func advanceVelocity(
        wished: SIMD2<Float>, gait: LocomotionGait, state: LocomotionStepState
    ) {
        let present = groundVelocity
        cyclicEvents = []
        if isPlayerGraph {
            cyclicEvents = footMotion.step(
                wish: Self.local(wished, yaw: state.yaw), topSpeed: topSpeed(of: gait),
                isThirdPerson: isThirdPerson, dt: state.dt
            )
            groundVelocity = Self.world(footMotion.velocity, yaw: state.yaw)
            return
        }
        groundVelocity = raceRamp.map { ramp in
            VelocityRamp.step(
                velocity: present, wanted: wished,
                limits: .race(
                    accelerationTime: ramp.accelerationTime,
                    decelerationTime: ramp.decelerationTime,
                    reference: max(topSpeed(of: gait), simd_length(present)),
                    turnRate: rampTurnRate
                ),
                deltaTime: state.dt
            )
        } ?? wished
        cyclicEvents = blendHold.event(from: present, wished: wished, to: groundVelocity)
            .map { [$0] } ?? []
    }

    /// The step's displacement is the present velocity, also when a clip gave it.
    func noteRootMotion(_ displacement: SIMD2<Float>, state: LocomotionStepState) {
        groundVelocity = displacement / state.dt
        footMotion.override(Self.local(groundVelocity, yaw: state.yaw))
    }

    /// The forward run speed of the movement type in use.
    private func topSpeed(of gait: LocomotionGait) -> Float {
        guard gait == .walk else { return speed(of: gait) }
        return speed(of: isRunAllowed ? .run : .walk)
    }

    /// The opposite of `local(_:yaw:)`.
    static func world(_ local: SIMD2<Float>, yaw: Float) -> SIMD2<Float> {
        SIMD2(cosf(yaw), sinf(yaw)) * local.y + SIMD2(sinf(yaw), -cosf(yaw)) * local.x
    }
}
