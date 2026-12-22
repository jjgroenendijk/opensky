// The race's acceleration times, which ramp a mover's speed and turn
// (docs/skyrim/formats/movement-types.md#acceleration).

/// Seconds, from the race's `DATA`. A larger time ramps more slowly.
nonisolated public struct MovementRamp: Equatable, Sendable {
    public var accelerationTime: Float
    public var decelerationTime: Float
    public var angularAccelerationTime: Float

    public init(accelerationTime: Float, decelerationTime: Float, angularAccelerationTime: Float) {
        self.accelerationTime = accelerationTime
        self.decelerationTime = decelerationTime
        self.angularAccelerationTime = angularAccelerationTime
    }

    /// The seconds a race's `time` stands for: one of size 0.0001 or less counts as 1.
    public static func seconds(_ time: Float) -> Float {
        abs(time) <= 0.0001 ? 1 : time
    }

    /// The times in combat pathing, where each rate is multiplied by its setting.
    public func inCombat(acceleration: Float, deceleration: Float, rotation: Float) -> Self {
        func shorter(_ time: Float, _ mult: Float) -> Float {
            mult > 0 ? Self.seconds(time) / mult : time
        }
        return Self(
            accelerationTime: shorter(accelerationTime, acceleration),
            decelerationTime: shorter(decelerationTime, deceleration),
            angularAccelerationTime: shorter(angularAccelerationTime, rotation)
        )
    }
}
