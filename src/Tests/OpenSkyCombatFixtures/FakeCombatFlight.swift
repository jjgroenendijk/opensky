// The ways out of a fight, as stored answers.

public import OpenSkyCombat
public import OpenSkyFormatsESM
import simd

@MainActor
public final class FakeCombatFlight: CombatFlightWorld {
    public var loadDoors: [CombatSearchDoor] = []
    public var mayLeave = true
    /// The index of the ally a path reaches first. Nil when no path reaches one.
    public var reachedAlly: Int? = 0
    public private(set) var allyPlaces: [[SIMD3<Float>]] = []
    public private(set) var left: [(actor: ReferenceKey, door: ReferenceKey)] = []
    public private(set) var lines: [ReferenceKey] = []

    public init() {}

    public func doors(for _: ReferenceKey) -> [CombatSearchDoor] {
        loadDoors
    }

    public func leave(_ key: ReferenceKey, by door: CombatSearchDoor) -> Bool {
        left.append((actor: key, door: door.key))
        return mayLeave
    }

    public func firstReached(
        of _: ReferenceKey, among goals: [SIMD3<Float>], avoiding _: [CombatWalk.Zone]
    ) -> Int? {
        allyPlaces.append(goals)
        return goals.isEmpty ? nil : reachedAlly
    }

    public func sayFleeLine(_ key: ReferenceKey, to _: ReferenceKey) {
        lines.append(key)
    }
}
