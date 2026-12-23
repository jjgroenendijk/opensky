import Foundation
public import OpenSkyFormatsESM
import OpenSkyPhysics

/// One landing and what it did, for `state` reads.
nonisolated public struct FallOutcome: Equatable, Sendable {
    public let actor: ReferenceKey
    public let height: Float
    public let speed: Float
    public let damage: Float
    /// The damage after perks and before the difficulty multiplier.
    public let perkedDamage: Float

    /// The editor ID of the player's extra landing sound; nil for a landing without one
    /// (docs/skyrim/audio/footstep-sounds.md#the-hard-landing).
    public var hardLandingSound: String? {
        guard actor == .player, perkedDamage > 0 else { return nil }
        return perkedDamage > 500 ? "FSTLandHardHeavy" : "FSTLandHardLight"
    }

    public init(
        actor: ReferenceKey, height: Float, speed: Float, damage: Float,
        perkedDamage: Float? = nil
    ) {
        self.actor = actor
        self.height = height
        self.speed = speed
        self.damage = damage
        self.perkedDamage = perkedDamage ?? damage
    }
}
