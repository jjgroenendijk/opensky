// How fast a turn on the spot speeds up (docs/skyrim/ai/path-animations.md#the-normal-turn).

nonisolated public enum NPCTurnPace: Equatable, Sendable {
    /// On a path that a package asks for: the race's angular acceleration time.
    case package
    /// Any other turn, and the rate that is left when a turn ends.
    case plain
    /// A plain turn of an actor with a face target of its own, which plays no Path End idle.
    case faceTarget

    /// The seconds the turn takes to reach its rate. An actor without a race time turns plainly.
    public func seconds(race: Float?) -> Float {
        switch self {
        case .package: race ?? Self.plainSeconds
        case .plain, .faceTarget: Self.plainSeconds
        }
    }

    static let plainSeconds: Float = 0.5
}
