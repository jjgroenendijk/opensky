// Movement values that locomotion, perception, and the movement readouts share.

/// One tuning value and the name of where it came from: a GMST, a MOVT record,
/// or an OpenSky fallback.
nonisolated public struct MovementSetting: Equatable, Sendable {
    public let value: Float
    public let source: String

    public init(value: Float, source: String) {
        self.value = value
        self.source = source
    }
}

/// Which gait the bridge resolved for a step. Sneak outranks sprint, which
/// outranks run: crouching cancels a sprint in vanilla rather than stacking
/// with it, and swimming replaces all three.
nonisolated public enum LocomotionGait: String, Equatable, Sendable {
    case walk
    case run
    case sprint
    case sneak
    case swim

    /// The gait whose footstep list plays: a flag gait plays its own, and any other plays the
    /// running list from the middle of walk and run speed on
    /// (docs/skyrim/audio/footstep-sounds.md#the-gait-list).
    public func footsteps(walkRunPlace place: Float?) -> LocomotionGait {
        switch self {
        case .swim, .sneak, .sprint: self
        case .walk, .run: place.map { $0 >= 0.5 } == true ? .run : .walk
        }
    }
}
