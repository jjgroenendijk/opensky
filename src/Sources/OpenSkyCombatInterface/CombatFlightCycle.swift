import Foundation

nonisolated public struct CombatFlightCycle: Equatable, Sendable {
    nonisolated public enum Stage: String, Equatable, Sendable {
        case air
        case perch
        case ground
    }

    /// A fight starts in the air, where a flying actor is found.
    public private(set) var stage = Stage.air
    public private(set) var stageSeconds: Float = 0
    /// The drawn length of the current ground attack.
    private var groundLength: Float = 0

    public init() {}

    /// Moves the stage clock on. An air stage ends on a perch when `roll` (0 to 1) is under
    /// the perch chance, else in a ground attack when a second roll is under the ground
    /// chance, else in another air stage. Perch and ground stages go back to the air.
    /// - Returns: true on the step the stage changed.
    public mutating func advance(
        seconds: Float, settings: CombatFlightSettings, roll: () -> Float
    ) -> Bool {
        guard seconds.isFinite, seconds > 0 else { return false }
        stageSeconds += seconds
        guard stageSeconds >= duration(of: stage, settings: settings) else { return false }
        switch stage {
        case .air:
            if roll() < settings.perchChance {
                stage = .perch
            } else if roll() < settings.groundChance {
                stage = .ground
                let low = min(settings.groundSecondsMin, settings.groundSeconds)
                groundLength = low + (settings.groundSeconds - low) * roll()
            }
        case .perch, .ground: stage = .air
        }
        stageSeconds = 0
        return true
    }

    public mutating func reset() {
        self = Self()
    }

    private func duration(of stage: Stage, settings: CombatFlightSettings) -> Float {
        let seconds = switch stage {
        case .air: settings.airSeconds
        case .perch: settings.perchSeconds
        case .ground: groundLength
        }
        return seconds.isFinite ? max(seconds, 0) : 0
    }
}
