// Static collision integration into exterior/interior CellScene. Synthetic
// ESM + NIF bytes only; no game content.

import Metal
import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable import OpenSkyPhysics
import OpenSkyRendering
import OpenSkyWorldTesting
import simd
import Testing

extension CellSceneBuilderTests {
    @Test(.enabled(if: Self.hasDevice)) func buildsPlacedStaticCollisionBesideScene() throws {
        try writeLooseFile("meshes/arch/solid.nif", collisionRenderNIF())
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(
                    formID: 0x200,
                    base: 0x100,
                    position: SIMD3(100, 200, 300),
                    scale: 2
                ) + refrRecord(
                    formID: 0x201,
                    base: 0x100,
                    position: SIMD3(-100, -200, -300)
                ),
                statRecords: statRecord(formID: 0x100, modelPath: "arch\\solid.nif")
            ),
            device: device
        )
        let scene = try builder.buildScene(
            worldspaceEditorID: "Tamriel", gridX: 6, gridY: -2
        )
        let collision = scene.staticCollision
        #expect(collision.stats.modelReferenceCount == 2)
        #expect(collision.stats.collisionModelReferenceCount == 2)
        #expect(collision.stats.shapeCount == 2)
        #expect(collision.stats.triangleCount == 0)
        #expect(collision.stats.loadFailureCount == 0)
        #expect(collision.indexNodeCount == 1)
        #expect(builder.collisionModels?.loadedCount == 1)
        let shape = try #require(collision.shapes.first(where: {
            $0.reference == FormID(0x200)
        }))
        let scale = NIFCollisionModel.havokToEngineScale
        #expect(abs(shape.bounds.min.x - (100 - 2 * scale)) < 0.01)
        #expect(abs(shape.bounds.max.z - (300 + 2 * scale)) < 0.01)
        let fixed = try #require(collision.fixedBodyBounds)
        #expect(abs(fixed.min.x - (-100 - scale)) < 0.01)
        #expect(abs(fixed.max.z - (300 + 2 * scale)) < 0.01)

        let drawn = try #require(scene.drawnReferences[0x200]?.first)
        #expect(drawn.transform.columns.3 == SIMD4(100, 200, 300, 1))
        #expect(!drawn.model.meshes.isEmpty)
    }

    @Test(.enabled(if: Self.hasDevice)) func countsDegenerateGeometryAsDecodeFailure() throws {
        try writeLooseFile("meshes/arch/degenerate.nif", degenerateCollisionNIF())
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(formID: 0x200, base: 0x100),
                statRecords: statRecord(
                    formID: 0x100,
                    modelPath: "arch\\degenerate.nif"
                )
            ),
            device: device
        )
        let collision = try builder.collisionBuilder.buildStaticCollision(
            worldspaceEditorID: "Tamriel",
            gridX: 6,
            gridY: -2
        )

        #expect(collision.shapes.isEmpty)
        #expect(collision.stats.shapeCount == 0)
        #expect(collision.stats.decodeFailureCount == 1)
        #expect(collision.stats.estimatedBytes == 0)
    }

    func degenerateCollisionNIF() -> Data {
        NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(collisionRef: 1)
            )),
            .init("bhkCollisionObject", NIFCollisionFixture.collisionObject(body: 2)),
            .init("bhkRigidBody", NIFCollisionFixture.rigidBody(shape: 3)),
            .init(
                "bhkConvexVerticesShape",
                NIFCollisionFixture.convexVertices([])
            )
        ])
    }
}
