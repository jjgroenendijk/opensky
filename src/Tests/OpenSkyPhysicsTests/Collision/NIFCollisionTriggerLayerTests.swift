// Rigid bodies on SkyrimLayer 12 (trigger), over synthetic in-code NIF payloads
// only. Layouts: NifTools nif.xml; docs/skyrim/formats/nif-collision.md.

@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import simd
import Testing

struct NIFCollisionTriggerLayerTests {
    /// Only a phantom sends trigger events, so a rigid body names no phantom layer.
    @Test(arguments: [(UInt8(12), UInt8(12)), (12, 1), (1, 12), (15, 15)])
    func aRigidBodyOnTheTriggerLayerIsNeitherSolidNorATrigger(
        worldLayer: UInt8, rigidLayer: UInt8
    ) throws {
        let body = try decodedBody(worldLayer: worldLayer, rigidLayer: rigidLayer)
        #expect(body.phantomLayer == nil)
        #expect(!body.isPlayerSolid)
    }

    @Test func aRigidBodyOnTheStaticLayerIsSolid() throws {
        #expect(try decodedBody(worldLayer: 1, rigidLayer: 1).isPlayerSolid)
    }

    private func decodedBody(worldLayer: UInt8, rigidLayer: UInt8) throws -> NIFCollisionBody {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(collisionRef: 1)
            )),
            .init("bhkCollisionObject", NIFCollisionFixture.collisionObject(body: 2)),
            .init("bhkRigidBody", NIFCollisionFixture.rigidBody(
                shape: 3,
                worldLayer: worldLayer,
                rigidLayer: rigidLayer
            )),
            .init("bhkBoxShape", NIFCollisionFixture.box(SIMD3(repeating: 1)))
        ]))
        return try #require(file.collisionModel().bodies.first)
    }
}
