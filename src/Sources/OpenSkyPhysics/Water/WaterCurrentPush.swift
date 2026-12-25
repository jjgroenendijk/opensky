// How a current moves an actor standing or swimming in it. Rules from the game's
// behaviour; see docs/skyrim/physics/water-physics.md#actors-in-a-current.

import OpenSkyFormatsMesh
import simd

/// What a race decides about current pushes.
nonisolated public struct WaterPushRace: Equatable, Sendable {
    /// `fWaterKnockdownVelocity` times the race size factor, Havok units per second.
    public var strongCurrent: Float
    /// A race that swims and neither walks nor flies is never pushed.
    public var isSwimOnly: Bool

    public init(strongCurrent: Float, isSwimOnly: Bool = false) {
        self.strongCurrent = strongCurrent
        self.isSwimOnly = isSwimOnly
    }

    /// `fWaterKnockdownVelocity` 5 times the normal size factor 0.75.
    public static let normal = WaterPushRace(strongCurrent: 5 * 0.75)
}

/// One actor's side of a current push.
nonisolated public struct WaterPushActor: Equatable, Sendable {
    /// The actor's own velocity this step, game units per second, z up.
    public var ownVelocity: SIMD3<Float>
    public var isSwimming: Bool
    /// The actor falls or jumps; an actor that flies is not in the air here.
    public var isInAir: Bool
    /// The forward run speed of the actor's present movement type.
    public var maximumSpeed: Float
    public var race: WaterPushRace

    public init(
        ownVelocity: SIMD3<Float>, isSwimming: Bool, isInAir: Bool,
        maximumSpeed: Float, race: WaterPushRace = .normal
    ) {
        self.ownVelocity = ownVelocity
        self.isSwimming = isSwimming
        self.isInAir = isInAir
        self.maximumSpeed = maximumSpeed
        self.race = race
    }
}

nonisolated public enum WaterCurrentPush {
    /// The velocity a current adds to an actor, game units per second.
    public static func velocity(
        current: SIMD3<Float>, actor: WaterPushActor
    ) -> SIMD3<Float> {
        guard !actor.race.isSwimOnly, current != .zero else { return .zero }
        let flat = SIMD2(current.x, current.y)
        let isStrong = simd_length(flat) / NIFCollisionModel.havokToEngineScale
            > actor.race.strongCurrent
        if isStrong {
            return current
        }
        guard actor.isSwimming || actor.isInAir else { return .zero }
        let own = SIMD2(actor.ownVelocity.x, actor.ownVelocity.y)
        let length = simd_length(actor.ownVelocity + current)
        guard length > actor.maximumSpeed else { return current }
        // The test takes the vertical part along; the cut leaves it as it is.
        let added = (own + flat) * (actor.maximumSpeed / length) - own
        // The cap only takes away what the current added.
        let push = simd_dot(added, flat) > 0 ? added : .zero
        return SIMD3(push.x, push.y, current.z)
    }
}
