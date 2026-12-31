// How far an actor turns with its weapon outside a fight
// (docs/skyrim/ai/path-animations.md#turns-on-the-spot).

nonisolated public enum CombatTurn: Equatable, Sendable {
    /// The first turn to an intruder.
    case warningStart
    /// A later turn to an intruder; it waits for the one that runs.
    case warning
    /// An aim at an intruder with a bow, a crossbow, or a staff, or any aim of a UseWeapon
    /// package.
    case aimedWeapon

    static let startDegrees: Float = 5

    public func degrees(raceAngular: Float?) -> Float {
        switch self {
        case .warningStart: Self.startDegrees
        case .warning: raceAngular.flatMap { $0.isFinite ? $0 : nil } ?? Self.startDegrees
        case .aimedWeapon: CombatAimTolerance.minimumDegrees
        }
    }
}
