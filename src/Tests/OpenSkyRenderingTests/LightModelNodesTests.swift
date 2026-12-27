// The nodes of a light's model: where it hangs in a hand and where it shines.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyRendering
import simd
import Testing

struct LightModelNodesTests {
    /// A root that is moved, a node at +Y 20, and `named` at +Z 5 below it.
    private static func model(named: String) -> Data {
        var bone = Data()
        bone.appendUInt32(2)
        bone.appendUInt32(3)
        return NIFFixture.file(
            blocks: [
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(
                        extraDataRefs: [3], translation: SIMD3(100, 0, 0)
                    ),
                    children: [1]
                )),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(
                        nameIndex: 0, translation: SIMD3(0, 20, 0),
                        rotationRows: [0, -1, 0, 1, 0, 0, 0, 0, 1]
                    ),
                    children: [2]
                )),
                .init("NiNode", NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(
                    nameIndex: 1, translation: SIMD3(4, 0, 5)
                ))),
                .init("NiStringExtraData", bone)
            ],
            strings: ["TorchFire", named, "Prn", "SHIELD"]
        )
    }

    /// The place of the root itself does not count, and the turn of a node between does.
    @Test func theLightHangsOnItsNode() throws {
        let data = MeshExtraData(fileSystem: InMemoryFileSource(files: [
            "meshes/torch.nif": Self.model(named: "attachlight"),
            "meshes/plain.nif": Self.model(named: "Other")
        ]))
        let torch = try #require(data.lightNodes(forPath: "torch.nif"))
        #expect(torch.parentBone == "SHIELD")
        #expect(simd_distance(torch.light.columns.3, SIMD4(0, 24, 5, 1)) < 1e-5)
        #expect(data.lightNodes(forPath: "Torch.nif") == torch)
        #expect(data.lightNodes(forPath: "plain.nif")?.light == matrix_identity_float4x4)
        #expect(data.lightNodes(forPath: "missing.nif") == nil)
        #expect(data.lightNodes(forPath: "") == nil)
    }

    /// The widest declination variation among a model's emitters; none without an emitter.
    @Test func theWidestEmitterVariationOfAModel() {
        func emitter(_ variation: Float) -> NIFFixture.Block {
            NIFFixture.Block("NiPSysSphereEmitter", NIFParticleFixture.sphereEmitter(
                base: NIFParticleFixture.modifierBase(),
                emitter: NIFParticleFixture.emitterBase(declinationVariation: variation), radius: 1
            ))
        }
        let flame = NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("NiParticleSystem", NIFParticleFixture.particleSystemSSE(
                dataRef: -1, modifierRefs: [2, 3]
            )),
            emitter(0.05), emitter(0.09)
        ], roots: [0])
        let data = MeshExtraData(fileSystem: InMemoryFileSource(files: [
            "meshes/flame.nif": flame, "meshes/plain.nif": Self.model(named: "Other")
        ]))
        #expect(data.widestDeclinationVariation(forPath: "flame.nif") == 0.09)
        #expect(data.widestDeclinationVariation(forPath: "Flame.nif") == 0.09)
        #expect(data.widestDeclinationVariation(forPath: "plain.nif") == nil)
        #expect(data.widestDeclinationVariation(forPath: "") == nil)
    }
}
