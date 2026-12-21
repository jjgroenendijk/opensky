import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData

/// What one soul trap did.
nonisolated public enum SoulTrapOutcome: Equatable, Sendable {
    case trapped(TrappedSoul, gem: FormID)
    /// No empty gem the caster carries holds the soul.
    case noGem(TrappedSoul)
    /// The caster is not resident, or the session cannot fill a gem.
    case notFilled
}
