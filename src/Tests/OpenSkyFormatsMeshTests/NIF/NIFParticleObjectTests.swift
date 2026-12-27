// The nodes that the emitters and the forces of a particle system stand at
// (docs/skyrim/rendering/particle-motion.md#start-place).

import Foundation
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFParticleObjectTests {
    /// Blocks: 0 the scene, 1 the emitter node at Y 192 with 2 its shape, 3 the system beside
    /// it, 4 a mesh emitter on the shape, 5 a sphere emitter on the node, 6 a drag at the node.
    private static func file() throws -> NIFFile {
        let corners: [SIMD4<Float>] = [.zero, SIMD4(3, 0, 0, 0), SIMD4(0, 3, 0, 0)]
        let shape = NIFFixture.bsTriShape(
            prefix: NIFFixture.avObjectPrefix(nameIndex: 2), attributes: 0x401, strideDwords: 4,
            vertexRecords: corners.map { corner in
                var record = Data()
                for axis in 0 ..< 4 {
                    record.appendFloat32(corner[axis])
                }
                return record
            },
            triangles: [0, 1, 2]
        )
        let base = NIFParticleFixture.modifierBase()
        let birth = NIFParticleFixture.emitterBase()
        return try NIFFile(data: NIFFixture.file(
            blocks: [
                NIFFixture.Block("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 0), children: [1, 3]
                )),
                NIFFixture.Block("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 1, translation: [0, 192, 0]),
                    children: [2]
                )),
                NIFFixture.Block("BSTriShape", shape),
                NIFFixture.Block("NiParticleSystem", NIFParticleFixture.particleSystemSSE(
                    dataRef: -1, modifierRefs: [4, 5, 6]
                )),
                NIFFixture.Block("NiPSysMeshEmitter", NIFParticleFixture.meshEmitter(
                    base: base, emitter: birth, meshRefs: [2], emitFrom: 3
                )),
                NIFFixture.Block("NiPSysSphereEmitter", NIFParticleFixture.sphereEmitter(
                    base: base, emitter: birth, emitterObjectRef: 1, radius: 5
                )),
                NIFFixture.Block("NiPSysDragModifier", NIFParticleParameterFixture.drag(
                    objectRef: 1, percentage: 0.1, range: 5
                ))
            ],
            strings: ["Scene", "EmitGeo", "EmitGeo:0"],
            roots: [0]
        ))
    }

    @Test func eachObjectKeepsTheNodesThatCarryIt() throws {
        let system = try #require(try Self.file().particleSystems().first)
        guard case let .mesh(source) = system.emitters.first?.shape else {
            Issue.record("no mesh emitter")
            return
        }
        let part = try #require(source.parts.first)
        #expect(part.objectNodes == ["emitgeo:0", "emitgeo", "scene"])
        #expect(part.positions == [SIMD3(0, 192, 0), SIMD3(3, 192, 0), SIMD3(0, 195, 0)])
        #expect(part.triangles == [SIMD3(0, 1, 2)])
        #expect(system.emitters.last?.objectNodes == ["emitgeo", "scene"])
        #expect(system.modifiers.first?.objectNodes == ["emitgeo", "scene"])
        #expect(system.followedNodes.contains("emitgeo:0"))
        // A controlled copy of a modifier still knows its object.
        #expect(system.modifiers.first?.controlled(by: [], at: 0).objectNodes.first == "emitgeo")
    }
}
