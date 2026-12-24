// How detection reads a target's movement: by its speed, sneaking or not.
// See docs/skyrim/ai/detection.md#the-formula.

public import OpenSkyPhysics

nonisolated public enum DetectionGait: Sendable {
    /// A slower target stands still for detection, in units a second.
    public static let movingSpeed: Float = 5

    /// The gait a target of `speed` counts with, nil when it stands still. `isRunning`
    /// says whether the speed is at or above the walk and run blend, so a sneaking target
    /// can count as running too.
    public static func gait(
        of gait: LocomotionGait, speed: Float, isRunning: Bool
    ) -> LocomotionGait? {
        guard speed >= movingSpeed else { return nil }
        switch gait {
        case .sprint, .swim: return gait
        case .walk, .run: return isRunning ? .run : .walk
        case .sneak: return isRunning ? .run : .sneak
        }
    }
}
