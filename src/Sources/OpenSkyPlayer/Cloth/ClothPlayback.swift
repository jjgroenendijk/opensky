// One cape on one actor: the shape the cloth moves, the bone it hangs from, and the delta
// stream that carries the cloth to the draw (docs/skyrim/actors/cape-cloth.md). The world steps it
// through `ClothCoordinator`; as a scene animation it only lives and unloads with the actor.

import Foundation
import Metal
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyPhysics
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyRenderResources
public import OpenSkyWorldInterface
import simd
import Synchronization

nonisolated public final class ClothPlayback: RenderAnimation {
    public let actor: FormID
    /// The bone the cape rides, from its `Prn` extra data.
    public let bone: String
    /// The cape mesh, whose draw reads `deltas`.
    public let mesh: RenderMesh
    public let deltas: FaceMorphBuffer
    /// The full size of the actor's skeleton box, before scale.
    public let bodySize: SIMD3<Float>
    /// The body capsule's radius in game units, set once.
    private let bodyRadius = Mutex<Float?>(nil)
    private let rest: [SIMD3<Float>]
    private let triangles: [UInt16]
    private let cloth = Mutex<VerletCloth?>(nil)

    init(
        actor: FormID, bone: String, mesh: RenderMesh, deltas: FaceMorphBuffer,
        bodySize: SIMD3<Float>
    ) {
        self.actor = actor
        self.bone = bone
        self.mesh = mesh
        self.deltas = deltas
        self.bodySize = bodySize
        rest = mesh.restPositions()
        triangles = mesh.triangleIndices()
    }

    /// The cloth of the actor wearing `assembly`, or nil when no worn part is the cape
    /// armour or its model has no object of the cape's name, matched without case.
    public static func make(
        actor: FormID,
        assembly: ActorAssembly<ActorRenderAsset>,
        cape: (armor: FormID?, node: String)?
    ) -> ClothPlayback? {
        guard let cape, let capeArmor = cape.armor else { return nil }
        let shapeName = cape.node
        let worn = assembly.models.first { model in
            guard case let .body(part) = model.role else { return false }
            switch part.origin {
            case let .skin(armor), let .outfit(armor): return armor == capeArmor
            }
        }
        guard
            let cape = worn,
            let mesh = cape.asset.model.meshes.first(where: {
                $0.name?.caseInsensitiveCompare(shapeName) == .orderedSame
            }),
            let bone = mesh.skinning?.boneNames.first,
            let deltas = attempt({
                try FaceMorphBuffer(device: mesh.vertexBuffer.device, simulating: mesh)
            })
        else { return nil }
        return ClothPlayback(
            actor: actor, bone: bone, mesh: mesh, deltas: deltas,
            bodySize: assembly.bodySize ?? .zero
        )
    }

    /// Half the box's larger horizontal size, at least 16 units.
    static func bodyRadius(size: SIMD3<Float>, scale: Float) -> Float {
        max(0.5 * scale * max(size.x, size.y), 16)
    }

    /// The draw's face morph entry, so the cape draws through the morphed pipeline.
    public var renderBinding: [ObjectIdentifier: FaceMorphBuffer] {
        [ObjectIdentifier(mesh): deltas]
    }

    /// One frame. `boneToActor` is the bone's pose in actor space; nil skips the frame.
    func step(
        seconds: Float, actorToWorld: float4x4, boneToActor: float4x4,
        capsules: [ClothCapsule]
    ) {
        let shapeToWorld = actorToWorld * boneToActor * mesh.localTransform
        let local: [SIMD3<Float>]? = cloth.withLock { state in
            guard var current = state else {
                state = VerletCloth(rest: rest, triangles: triangles, shapeToWorld: shapeToWorld)
                return nil
            }
            current.step(seconds: seconds, shapeToWorld: shapeToWorld, capsules: capsules)
            state = current
            return current.localPositions(shapeToWorld: shapeToWorld)
        }
        guard let local else { return }
        deltas.setPositionDeltas(zip(local, rest).map { $0 - $1 })
    }

    /// The body capsule in world space: vertical from the actor's feet, raised 50 units at
    /// the top on each refresh. The first call sets the radius for the life of the cloth.
    func bodyCapsule(actorToWorld: float4x4, scale: Float) -> ClothCapsule {
        let origin = actorToWorld.columns.3
        let feet = SIMD3(origin.x, origin.y, origin.z)
        let radius = bodyRadius.withLock { known in
            let radius = known ?? Self.bodyRadius(size: bodySize, scale: scale)
            known = radius
            return radius
        }
        return ClothCapsule(
            start: feet + SIMD3(0, 0, radius),
            end: feet + SIMD3(0, 0, bodySize.z * scale - radius + 50),
            radius: radius
        )
    }

    public func update(at _: Float) -> Int {
        0
    }
}
