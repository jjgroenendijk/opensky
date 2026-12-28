import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

/// What one step of the ramp turns and runs by.
nonisolated struct NPCRampRates {
    /// The fastest turn, in radians a second.
    let turn: Float
    /// The movement type's own turn rate.
    let typeTurn: Float
    /// The run speed the ramp times refer to.
    let run: Float
}

/// The race's ramps for a walker: the heading turns with an angle controller, and the
/// speed follows a velocity step toward the wanted velocity.
nonisolated public struct NPCRaceRamp: Equatable, Sendable {
    /// The flat speed the ramp has reached, in units a second.
    public internal(set) var speed: Float = 0
    /// The heading controller the race's angular acceleration drives.
    public internal(set) var turnController = AngleController()

    /// The most speed a second of `times` takes off. `run` is the run speed.
    func deceleration(_ times: MovementRamp, run: Float) -> Float {
        rates(times, run: run).deceleration
    }

    /// The most speed a second of `times` adds and takes off.
    func rates(
        _ times: MovementRamp, run: Float
    ) -> (acceleration: Float, deceleration: Float) {
        let limits = VelocityRamp.Limits.race(
            accelerationTime: times.accelerationTime, decelerationTime: times.decelerationTime,
            reference: max(run, speed), turnRate: 0
        )
        return (limits.acceleration, limits.deceleration)
    }

    /// One step toward `target` from heading `yaw`.
    mutating func step(
        toward target: (speed: Float, yaw: Float), from yaw: Float,
        ramp: (times: MovementRamp, rates: NPCRampRates),
        frameTime: Float
    ) -> (speed: Float, yaw: Float) {
        let rates = ramp.rates
        let ramp = ramp.times
        let deltaTime = max(frameTime, 0)
        let turn = turnController.step(
            error: remainder(target.yaw - yaw, 2 * Float.pi), maximumRate: rates.turn,
            acceleration: AngleController.acceleration(
                rate: turnController.rate, turnRate: rates.typeTurn,
                time: ramp.angularAccelerationTime
            ),
            deltaTime: deltaTime
        )
        let heading = remainder(yaw + turn, 2 * Float.pi)
        let reference = max(rates.run, speed)
        let limits = VelocityRamp.Limits.race(
            accelerationTime: ramp.accelerationTime, decelerationTime: ramp.decelerationTime,
            reference: reference, turnRate: rates.turn
        )
        let velocity = VelocityRamp.step(
            velocity: SIMD2(cos(yaw), sin(yaw)) * speed,
            wanted: SIMD2(cos(heading), sin(heading)) * target.speed,
            limits: limits, deltaTime: deltaTime
        )
        speed = simd_length(velocity)
        return (speed, heading)
    }
}
