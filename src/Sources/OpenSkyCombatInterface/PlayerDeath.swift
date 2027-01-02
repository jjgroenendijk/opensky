import OpenSkyGameData

nonisolated public enum PlayerDeathPhase: Equatable, Sendable {
    case alive
    /// With the health of the last step, to tell a rise from a drop.
    case bleedingOut(health: Float)
    case dead(seconds: Float)
    /// The reload was asked for; the next load sets the phase back to `alive`.
    case reloading

    /// From the fatal hit to the next load.
    public var isDead: Bool {
        switch self {
        case .dead, .reloading: true
        case .alive, .bleedingOut: false
        }
    }
}

/// What one step of the player's death asks of the app.
nonisolated public enum PlayerDeathCommand: Equatable, Sendable {
    case enterBleedout
    case leaveBleedout
    /// A helpless essential player gets a part of the base health.
    case spareHealth
    case die
    case reloadNewestSave
}

/// What the player's death reads each frame.
nonisolated public struct PlayerHealthSample: Equatable, Sendable {
    public var points: Float
    public var atZero: ZeroHealthOutcome
    /// `SetNoBleedoutRecovery(true)` keeps the player down.
    public var isHeld: Bool

    public init(points: Float, atZero: ZeroHealthOutcome, isHeld: Bool = false) {
        self.points = points
        self.atZero = atZero
        self.isHeld = isHeld
    }
}
