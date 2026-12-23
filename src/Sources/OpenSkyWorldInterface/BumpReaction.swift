import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
import simd

/// The player touching one NPC this frame.
nonisolated public struct BumpContact: Equatable, Sendable {
    public let actor: ReferenceKey
    public let actorFeet: SIMD3<Float>
    public let playerFeet: SIMD3<Float>
    /// The player sprints or is fast, so the reaction has no delay.
    public var isBig = false
    /// Degrees from 0 to 360, clockwise from the actor's facing to the player.
    public var direction: Float = 0

    public init(actor: ReferenceKey, actorFeet: SIMD3<Float>, playerFeet: SIMD3<Float>) {
        self.actor = actor
        self.actorFeet = actorFeet
        self.playerFeet = playerFeet
    }
}

/// What the bump rule asks of the world.
nonisolated public enum BumpCommand: Equatable, Sendable {
    /// Say the bump line (`ACAC`).
    case speak(ReferenceKey)
    /// Play the bump idle.
    case react(ReferenceKey, direction: Float, isSmall: Bool)
    case move(ReferenceKey, to: SIMD3<Float>)
}
