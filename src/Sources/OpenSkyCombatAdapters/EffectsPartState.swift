import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface

/// What the parts of `EffectsWorldAdapter` share between frames.
@MainActor
public final class EffectsPartState {
    public var cameraPosition: SIMD3<Float>?
    /// The weather `NNAM` effects shown now.
    var weatherEffects: Set<FormID> = []
    /// Each actor's race, because a read walks the template chain. Kept until
    /// `raceRevision` changes.
    var races: [ReferenceKey: Race?] = [:]
    var raceRevision: UInt64?
    /// When the impulse step last ran, for the splash timer.
    var lastImpulseStep: TimeInterval?
    /// The heartbeat's script-sound instance; 0 when none plays.
    public var heartbeatSound: Int32 = 0
    /// The destructible objects a stage keeps damaging.
    public var burns = DestructionBurns()
    /// The On Hit sounds that last until their effect ends.
    public var lastingHitSounds = LastingHitSounds()
    /// The look of each `HAZD`, read once.
    var hazardLooks: [ReferenceKey: HazardLook] = [:]
    /// The turn of each splash's particle.
    let splashTurns = RandomStream(seed: splashTurnSeed)
    private static let splashTurnSeed: UInt64 = 0x5350_4C41
    private var spawnedHazards: UInt64 = 0

    public init() {}

    /// The top bit marks effect spawns, so no world-state spawn uses the key.
    private static let effectSpawnBit: UInt64 = 0x8000_0000_0000_0000

    public func nextHazardKey() -> ReferenceKey {
        spawnedHazards += 1
        return .generated(Self.effectSpawnBit | spawnedHazards)
    }
}
