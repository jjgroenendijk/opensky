// What a line through an actor meets first: the bodies of a model it carries, such as a
// shield, or its own bodies. See docs/skyrim/combat/projectiles.md#an-arrow-on-a-shield.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
public import simd

/// Where a line enters a body.
nonisolated public struct BodyRayHit: Equatable, Sendable {
    public let distance: Float
    public let normal: SIMD3<Float>
    /// The `MATT` of the shape, for a carried model.
    public var material: FormID?
    /// The bone, for the skeleton of an actor.
    public var node: String?

    public init(distance: Float, normal: SIMD3<Float>, material: FormID? = nil) {
        self.distance = distance
        self.normal = normal
        self.material = material
    }
}

/// The rigid bodies of one carried model, in the frame of the node it hangs on.
nonisolated public struct CarriedModelBody: Sendable {
    private struct Piece: Sendable {
        let volume: DynamicCollisionVolume
        let material: FormID?
    }

    private let pieces: [Piece]

    /// Nil for a model without a solid body, such as the Spriggan shield.
    public init?(model: NIFCollisionModel, scale: Float, materials: MaterialTypeIndex? = nil) {
        guard scale > 0, scale.isFinite else { return nil }
        let scaling = MatrixMath.scale(uniform: scale)
        pieces = model.bodies.filter { $0.carrier != .shapePhantom }.flatMap { body in
            body.shapes.compactMap { shape -> Piece? in
                DynamicCollisionVolume.make(from: shape.geometry)?
                    .transformed(by: scaling * body.transform * shape.transform)
                    .map { volume in
                        Piece(volume: volume, material: shape.material.flatMap {
                            materials?.material(forHavokMaterial: $0)
                        })
                    }
            }
        }
        guard !pieces.isEmpty else { return nil }
    }

    /// The first body `ray` meets with the node at `nodeToWorld`, whose scale is ignored.
    public func firstHit(along ray: RaySegment, nodeToWorld: float4x4) -> BodyRayHit? {
        guard let pose = RagdollPose(matrix: nodeToWorld) else { return nil }
        let local = ray.inFrame(of: pose)
        return pieces.compactMap { piece in
            piece.volume.entry(of: local).map {
                BodyRayHit(
                    distance: $0.distance, normal: pose.orientation.act($0.normal),
                    material: piece.material
                )
            }
        }.min { $0.distance < $1.distance }
    }
}

nonisolated extension RagdollDefinition {
    /// The first posed body of the skeleton that `ray` meets.
    public func firstHit(
        along ray: RaySegment, animatedBoneMatrices: [float4x4], actorToWorld: float4x4
    ) -> BodyRayHit? {
        bones.compactMap { bone -> BodyRayHit? in
            guard
                animatedBoneMatrices.indices.contains(bone.boneIndex),
                let pose = RagdollPose(
                    matrix: actorToWorld * animatedBoneMatrices[bone.boneIndex]
                        * bone.bindBoneInverse
                )
            else { return nil }
            let local = ray.inFrame(of: pose).moved(by: -bone.body.centerOfMass)
            return bone.body.volumes.compactMap { $0.entry(of: local) }
                .min { $0.distance < $1.distance }
                .map { entry in
                    var hit = BodyRayHit(
                        distance: entry.distance, normal: pose.orientation.act(entry.normal)
                    )
                    hit.node = bone.boneName
                    return hit
                }
        }.min { $0.distance < $1.distance }
    }
}

nonisolated extension RaySegment {
    fileprivate func inFrame(of pose: RagdollPose) -> RaySegment {
        let inverse = pose.orientation.inverse
        return RaySegment(
            origin: inverse.act(origin - pose.position), direction: inverse.act(direction),
            maximumDistance: maximumDistance
        )
    }

    fileprivate func moved(by offset: SIMD3<Float>) -> RaySegment {
        RaySegment(origin: origin + offset, direction: direction, maximumDistance: maximumDistance)
    }
}

nonisolated extension DynamicCollisionVolume {
    /// How close a stepped line counts as touching a round volume.
    private static let touchDistance: Float = 0.01
    private static let traceSteps = 128

    /// Where `ray` enters the volume; distance 0 from inside it.
    func entry(of ray: RaySegment) -> BodyRayHit? {
        switch self {
        case let .hull(_, planes): Self.entry(of: ray, into: planes)
        case let .radial(first, second, _): entry(of: ray, around: (first, second))
        }
    }

    private static func entry(
        of ray: RaySegment, into planes: [DynamicCollisionPlane]
    ) -> BodyRayHit? {
        var near: Float = 0
        var far = ray.maximumDistance
        var normal = -ray.direction
        for plane in planes {
            let height = simd_dot(plane.normal, ray.origin) - plane.offset
            let slope = simd_dot(plane.normal, ray.direction)
            if abs(slope) < Float.ulpOfOne {
                guard height <= 0 else { return nil }
                continue
            }
            let crossing = -height / slope
            if slope > 0 {
                far = min(far, crossing)
            } else if crossing > near {
                near = crossing
                normal = plane.normal
            }
            guard near <= far else { return nil }
        }
        return BodyRayHit(distance: near, normal: normal)
    }

    /// Steps along the ray by the free distance to the surface, so no step can pass it.
    private func entry(
        of ray: RaySegment, around segment: (SIMD3<Float>, SIMD3<Float>)
    ) -> BodyRayHit? {
        var travelled: Float = 0
        for _ in 0 ..< Self.traceSteps {
            let point = ray.origin + ray.direction * travelled
            let gap = distance(to: point)
            if gap <= Self.touchDistance {
                let away = point - DynamicCollisionMath.closestPoint(onSegment: segment, to: point)
                let normal = simd_length(away) > 0 ? simd_normalize(away) : -ray.direction
                return BodyRayHit(distance: travelled, normal: normal)
            }
            travelled += gap
            guard travelled <= ray.maximumDistance else { return nil }
        }
        return nil
    }
}
