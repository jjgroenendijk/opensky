// The hit body of an actor that lies closest to a point, which is how a blow without a
// projectile finds what it struck (docs/skyrim/formats/body-parts.md#which-part-a-hit-strikes).

public import simd

nonisolated extension RagdollDefinition {
    /// The bone whose posed body shape is closest to `point`; the first one on a tie. A body
    /// without a biped part number is left out, and so is a bone the pose lacks.
    public func closestBone(
        to point: SIMD3<Float>, animatedBoneMatrices: [float4x4], actorToWorld: float4x4
    ) -> RagdollBoneDefinition? {
        var closest: (bone: RagdollBoneDefinition, distance: Float)?
        for bone in bones {
            guard
                let part = bone.bipedPart, part != 0,
                animatedBoneMatrices.indices.contains(bone.boneIndex),
                let pose = RagdollPose(
                    matrix: actorToWorld * animatedBoneMatrices[bone.boneIndex]
                        * bone.bindBoneInverse
                )
            else { continue }
            let local = pose.orientation.inverse.act(point - pose.position)
                - bone.body.centerOfMass
            guard let distance = bone.body.volumes.map({ $0.distance(to: local) }).min()
            else { continue }
            if closest.map({ distance < $0.distance }) ?? true {
                closest = (bone, distance)
            }
        }
        return closest?.bone
    }
}

nonisolated extension DynamicCollisionVolume {
    /// How many times the hull's nearest point goes round its planes.
    private static let nearestPointSweeps = 32

    /// From `point` to the volume's surface; negative inside it.
    func distance(to point: SIMD3<Float>) -> Float {
        switch self {
        case let .radial(first, second, radius):
            let nearest = DynamicCollisionMath.closestPoint(onSegment: (first, second), to: point)
            return simd_distance(nearest, point) - radius
        case let .hull(_, planes):
            let outside = planes.map { simd_dot($0.normal, point) - $0.offset }.max() ?? .infinity
            guard outside > 0, outside.isFinite else { return outside }
            return simd_distance(point, Self.nearestPoint(inside: planes, to: point))
        }
    }

    /// Dykstra's projection: each plane pushes the point in, and hands back its last push
    /// first, so the result is the nearest point and not only one inside.
    private static func nearestPoint(
        inside planes: [DynamicCollisionPlane], to point: SIMD3<Float>
    ) -> SIMD3<Float> {
        var nearest = point
        var pushes = [SIMD3<Float>](repeating: .zero, count: planes.count)
        for _ in 0 ..< nearestPointSweeps {
            for (index, plane) in planes.enumerated() {
                let free = nearest + pushes[index]
                let over = max(0, simd_dot(plane.normal, free) - plane.offset)
                pushes[index] = plane.normal * over
                nearest = free - pushes[index]
            }
        }
        return nearest
    }
}
