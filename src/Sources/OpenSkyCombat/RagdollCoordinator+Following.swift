// The place of an actor that is a ragdoll: its walk ends in the kill step, and its position
// and heading then follow the root body (docs/skyrim/physics/ragdoll.md#where-a-ragdoll-is).

import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension RagdollCoordinator {
    /// The speed of a dying actor's bodies when no hit force is known, in units a second.
    static let deathDriftSpeed: Float = 35

    public func haltDying(_ key: ReferenceKey) {
        let direction = world.haltDying(key)
        guard (deathImpulses[key] ?? .zero) == .zero else { return }
        deathDrifts[key] = direction * Self.deathDriftSpeed
    }

    /// One command for each actor whose root body moved or came to rest. An actor on its way
    /// up stands where its clip starts. The player's own body keeps its place.
    func followBodies(runtime: RagdollRuntime) -> [RagdollCommand] {
        var places: [ReferenceKey: RagdollBodyPlace] = [:]
        var commands: [RagdollCommand] = []
        for entry in runtime.world.ragdolls where entry.key != .player {
            let key = entry.key
            guard !knockdowns.isGettingUp(key), let root = entry.instance.rootPose else { continue }
            let place = RagdollBodyPlace(
                position: root.position,
                heading: MatrixMath.eulerAngles(of: root.orientation).z,
                isAtRest: entry.instance.isSettled
            )
            places[key] = place
            if followedBodies[key] != place {
                commands.append(.followBody(key, place))
            }
        }
        followedBodies = places
        return commands
    }
}
