// What an actor that flees in a fight asks of the world.
// See docs/skyrim/combat/fleeing.md#the-door.

public import OpenSkyFormatsESM
import simd

@MainActor
public protocol CombatFlightWorld {
    /// The load doors `key` may open and flee through: those into its own encounter zone, or
    /// all when that zone has no combat boundary.
    func doors(for key: ReferenceKey) -> [CombatSearchDoor]
    /// `key` stands at `door` and goes through it. False when it cannot.
    func leave(_ key: ReferenceKey, by door: CombatSearchDoor) -> Bool
    /// Which of `goals` the cheapest path of `key` round `zones` reaches.
    func firstReached(
        of key: ReferenceKey, among goals: [SIMD3<Float>], avoiding zones: [CombatWalk.Zone]
    ) -> Int?
    func sayFleeLine(_ key: ReferenceKey, to target: ReferenceKey)
}

/// A world without doors, where nobody speaks.
public struct NoCombatFlight: CombatFlightWorld {
    public init() {}

    public func doors(for _: ReferenceKey) -> [CombatSearchDoor] {
        []
    }

    public func leave(_: ReferenceKey, by _: CombatSearchDoor) -> Bool {
        false
    }

    public func firstReached(
        of _: ReferenceKey, among _: [SIMD3<Float>], avoiding _: [CombatWalk.Zone]
    ) -> Int? {
        nil
    }

    public func sayFleeLine(_: ReferenceKey, to _: ReferenceKey) {}
}

extension CombatLoopWorld {
    public var combatFlight: any CombatFlightWorld {
        NoCombatFlight()
    }
}
