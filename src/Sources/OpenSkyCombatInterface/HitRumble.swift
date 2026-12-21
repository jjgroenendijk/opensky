// The controller rumble of a weapon hit on or by the player. The values are the program's
// own. See docs/skyrim/combat/hit-reactions.md#the-flash-of-a-weapon-hit.

nonisolated public struct HitRumble: Equatable, Sendable {
    /// Which motor runs: the big, low-frequency one, or the small, high-frequency one.
    public enum Motor: Equatable, Sendable {
        case lowFrequency
        case highFrequency
    }

    public let motor: Motor
    public let strength: Float
    public let seconds: Float

    public init(motor: Motor, strength: Float, seconds: Float) {
        self.motor = motor
        self.strength = strength
        self.seconds = seconds
    }

    /// A blocked hit buzzes on the small motor. An open one shakes the big motor, harder
    /// when the player takes it.
    public static func hit(playerIsStruck: Bool, blocked: Bool) -> Self {
        if blocked {
            return Self(motor: .highFrequency, strength: 0.5, seconds: 0.3)
        }
        return Self(motor: .lowFrequency, strength: playerIsStruck ? 0.75 : 0.5, seconds: 0.3)
    }
}
