// What a save keeps of an object with several bodies
// (docs/skyrim/physics/objects-with-several-bodies.md#what-a-save-keeps).

public import OpenSkyFormatsESM
public import OpenSkyGameData
import simd

nonisolated extension DynamicBodyWorld {
    /// A part saved this far from its reference is not placed.
    static let savedPartReach: Float = 4096

    /// Marks the objects whose reference moved, and those that woke up after a rest.
    mutating func noteMovedObjects() {
        let parts = bodies.filter { $0.part != nil && !$0.isAnchor }
        let present = Set(parts.map(\.key))
        let awake = Set(parts.lazy.filter { !$0.isSleeping }.map(\.key))
        movedObjects.formIntersection(present)
        movedObjects.formUnion(restingObjects.intersection(awake))
        for body in parts where body.movesReference {
            guard
                let placed = placedPoses[body.key],
                body.instanceDelta(
                    fromPlacedPosition: placed.position, orientation: placed.orientation
                ) != nil
            else { continue }
            movedObjects.insert(body.key)
        }
        restingObjects = present.subtracting(awake)
    }

    /// The bodies of `key` for a save, or nil when physics did not move the object.
    public func savedBodies(of key: ReferenceKey) -> [SavedBody]? {
        guard movedObjects.contains(key) else { return nil }
        return bodies.filter { $0.key == key && !$0.isAnchor }.map {
            SavedBody(
                position: $0.position, rotation: $0.orientation.vector,
                speeds: $0.isSleeping ? nil : SavedBody.Speeds(
                    linear: $0.linearVelocity, angular: $0.angularVelocity
                )
            )
        }
    }

    /// Puts the parts of a loaded object back. Nothing moves when the model has another number
    /// of bodies. A body on the root node stands where the reference does.
    public mutating func restore(_ saved: [SavedBody], of key: ReferenceKey) {
        let parts = bodies.indices.filter { bodies[$0].key == key && !bodies[$0].isAnchor }
        guard parts.count == saved.count, let placed = placedPoses[key] else { return }
        movedObjects.insert(key)
        for (index, body) in zip(parts, saved) {
            let isNear = simd_distance(body.position, placed.position) < Self.savedPartReach
            if isNear, bodies[index].part?.isOnRoot != true {
                bodies[index].position = body.position
                bodies[index].orientation = simd_quatf(vector: body.rotation)
            }
            guard let speeds = body.speeds else {
                bodies[index].putToRest()
                continue
            }
            bodies[index].wake()
            bodies[index].linearVelocity = speeds.linear
            bodies[index].angularVelocity = speeds.angular
        }
    }
}
