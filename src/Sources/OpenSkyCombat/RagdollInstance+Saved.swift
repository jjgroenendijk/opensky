// The bodies of a ragdoll to and from what a save keeps of them
// (docs/skyrim/physics/ragdoll.md#the-saved-pose).

import OpenSkyActorsInterface
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import simd

nonisolated extension SavedRagdoll {
    /// A body further than this from its actor stays where the model puts it.
    static let reach: Float = 4096
    /// At or below this in each part of every speed, in Havok units, a loaded corpse rests.
    static let restSpeed: Float = 0.001

    init(_ instance: RagdollInstance) {
        self.init(bodies: instance.bodies.map { body in
            Body(
                position: body.position, rotation: body.orientation.vector,
                speeds: body.isSleeping ? nil : Speeds(
                    linear: body.linearVelocity, angular: body.angularVelocity
                )
            )
        })
    }

    /// Whether no body moves, as the load of a save tests it.
    var isStill: Bool {
        bodies.allSatisfy { body in
            guard let speeds = body.speeds else { return true }
            let linear = simd_abs(speeds.linear) / NIFCollisionModel.havokToEngineScale
            return max(linear.max(), simd_abs(speeds.angular).max()) <= Self.restSpeed
        }
    }
}

nonisolated extension RagdollInstance {
    /// Puts the bodies back. Nothing moves when the model has another number of bodies.
    mutating func restore(_ saved: SavedRagdoll, near place: SIMD3<Float>, atRest: Bool) {
        guard saved.bodies.count == bodies.count else { return }
        for (index, body) in saved.bodies.enumerated()
            where simd_distance(body.position, place) <= SavedRagdoll.reach
        {
            bodies[index].position = body.position
            bodies[index].orientation = simd_quatf(vector: body.rotation)
            bodies[index].linearVelocity = body.speeds?.linear ?? .zero
            bodies[index].angularVelocity = body.speeds?.angular ?? .zero
        }
        guard atRest else { return }
        for index in bodies.indices {
            bodies[index].putToRest()
        }
    }
}
