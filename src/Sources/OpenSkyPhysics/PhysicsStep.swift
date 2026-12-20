// The fixed-step clock and the world constants every physics integrator shares.

nonisolated public enum PhysicsStep {
    /// Downward acceleration in game units per second squared: the game's 9.81 Havok
    /// units per second squared, in game units.
    public static let gravity: Float = 9.81 * havokToGameUnits
    /// Game units in one Havok unit.
    public static let havokToGameUnits: Float = 69.99125
    /// The steepest surface a capsule still stands on, going up or down.
    public static let maximumSlopeDegrees: Float = 47
    /// One integration step.
    public static let fixedTimeStep: Float = 1 / 120
    /// The longest frame the accumulator takes in, so a stall does not queue
    /// a burst of steps.
    public static let maximumFrameTime: Float = 0.1
}
