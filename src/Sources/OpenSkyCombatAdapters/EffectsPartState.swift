import Foundation
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface

/// What the parts of `EffectsWorldAdapter` share between frames.
@MainActor
public final class EffectsPartState {
    public var cameraPosition: SIMD3<Float>?
    /// The weather `NNAM` effects shown now.
    var weatherEffects: Set<FormID> = []
    /// Each actor base's race, read once: the race comes from the base's records, which do
    /// not change while the game runs, and each read walks the template chain.
    var racesByBase: [UInt32: Race?] = [:]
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
    private var spawnedHazards: UInt64 = 0

    public init() {}

    /// The top bit marks effect spawns, so no world-state spawn uses the key.
    private static let effectSpawnBit: UInt64 = 0x8000_0000_0000_0000

    public func nextHazardKey() -> ReferenceKey {
        spawnedHazards += 1
        return .generated(Self.effectSpawnBit | spawnedHazards)
    }
}
