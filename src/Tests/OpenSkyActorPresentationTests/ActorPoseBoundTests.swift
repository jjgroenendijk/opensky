// An actor's culling sphere merges its skinned meshes' posed bone spheres, placed by each
// mesh's own transform (docs/skyrim/rendering/actor-culling.md). A prop keeps the build's bounds.
// Needs a Metal device.

import Metal
@testable import OpenSkyActorPresentation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyWorldInterface
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct ActorPoseBoundTests {
    private static let device = MTLCreateSystemDefaultDevice()

    private static func model(
        device: any MTLDevice,
        spheres: [SIMD4<Float>]
    ) throws -> RenderModel {
        let positions: [SIMD3<Float>] = [SIMD3(-30, 0, 0), SIMD3(30, 0, 0), SIMD3(0, 0, 60)]
        let skinning = MeshSkinning(
            weights: Array(repeating: SIMD4(1, 0, 0, 0), count: positions.count),
            boneIndices: Array(repeating: .zero, count: positions.count),
            bindPoseMatrices: [matrix_identity_float4x4],
            boneNames: ["root"],
            skinToBoneMatrices: [matrix_identity_float4x4],
            boneSpheres: spheres
        )
        let mesh = Mesh(
            name: "Body", transform: MatrixMath.translation(SIMD3(0, 0, 10)),
            positions: positions,
            normals: Array(repeating: SIMD3(0, 1, 0), count: positions.count),
            tangents: [], bitangents: [],
            uvs: Array(repeating: .zero, count: positions.count),
            colors: Array(repeating: SIMD4(repeating: 1), count: positions.count),
            indices: [0, 1, 2], materialSlot: 0, skinning: skinning
        )
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        return try RenderModel(
            device: device,
            model: Model(meshes: [mesh], materials: [Material.fallback], skippedShapeCount: 0)
        ) { _, _ in texture }
    }

    private static func playback(models: [RenderModel]) throws -> ActorAnimationPlayback {
        let clip = try BehaviorFixture.splineClip(boneIndex: 0)
        return ActorAnimationPlayback(
            actor: FormID(0x600),
            clip: ActorAnimationClip(
                skeleton: BehaviorProjectFixture.rig, animation: clip.animation,
                binding: clip.binding
            ),
            models: models
        )
    }

    @Test(.enabled(if: Self.device != nil))
    func theActorSphereIsTheMeshSpherePlacedByTheMesh() throws {
        let device = try #require(Self.device)
        let model = try Self.model(device: device, spheres: [SIMD4(0, 0, 50, 30)])
        let actor = try Self.playback(models: [model])

        let bound = try #require(actor.poseBound)
        #expect(simd_distance(bound.center, SIMD3(0, 0, 60)) < 1e-3)
        #expect(abs(bound.radius - 30) < 1e-3)
        #expect(ActorPropPlayback(actor: actor, model: model).poseBound == nil)
    }

    @Test(.enabled(if: Self.device != nil))
    func meshesWithoutBoneSpheresGiveNoSphere() throws {
        let device = try #require(Self.device)
        let actor = try Self.playback(models: [Self.model(device: device, spheres: [])])
        #expect(actor.poseBound == nil)
    }

    @Test func anActorWithoutADrawnMeshHasNothingToPick() throws {
        let actor = try Self.playback(models: [])
        let place = matrix_identity_float4x4
        #expect(actor.pickShapes(placedBy: place, from: .zero, within: 180).isEmpty)
    }

    /// The pick tests a skinned mesh as a sphere, and one fixed to a bone as triangles.
    @Test(.enabled(if: Self.device != nil))
    func thePickTakesTheDrawnMeshesWhereTheActorStands() throws {
        let device = try #require(Self.device)
        let place = MatrixMath.translation(SIMD3(100, 0, 0))
        let skinned = try Self.playback(models: [
            Self.model(device: device, spheres: [SIMD4(0, 0, 50, 30)])
        ])
        guard
            case let .sphere(sphere)? = skinned
                .pickShapes(placedBy: place, from: .zero, within: 180).first
        else {
            Issue.record("a skinned mesh is tested as a sphere")
            return
        }
        #expect(simd_distance(sphere.center, SIMD3(100, 0, 60)) < 1e-3)
        #expect(skinned.pickShapes(placedBy: place, from: .zero, within: 10).isEmpty)

        let fixed = try Self.playback(models: [Self.model(device: device, spheres: [])])
        guard
            case let .triangles(vertices, indices, transform)? = fixed
                .pickShapes(placedBy: place, from: .zero, within: 180).first
        else {
            Issue.record("a mesh without a skin is tested by its triangles")
            return
        }
        #expect(vertices.count == 3 && indices == [0, 1, 2])
        #expect(simd_distance(transform.columns.3, SIMD4(100, 0, 10, 1)) < 1e-3)
        #expect(fixed.pickShapes(placedBy: place, from: .zero, within: 10).isEmpty)
    }
}
