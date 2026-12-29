// The model of a placed light that is off has no flame and no glow
// (docs/skyrim/formats/lighting.md#the-model-of-a-placed-light).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFLightOffTests {
    private static let glow = SIMD3<Float>(1, 0.5, 0)

    /// The flame node with a shape and a particle system, a node with the stick, and the
    /// same stick shape on the root.
    private func torch(flameName: String = "TorchFire") throws -> NIFFile {
        let shape = NIFFixture.Block("BSTriShape", NIFFixture.bsTriShape(
            shaderPropertyRef: 5, attributes: 0x401, strideDwords: 4,
            vertexRecords: [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)].map {
                var record = Data()
                for value in [$0.x, $0.y, $0.z, 0] {
                    record.appendFloat32(value)
                }
                return record
            },
            triangles: [0, 1, 2]
        ))
        return try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2, 4])),
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 0), children: [3, 6]
            )),
            .init("NiNode", NIFFixture.niNode(children: [4])),
            shape,
            shape,
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty(
                emissiveColor: Self.glow
            )),
            .init("NiParticleSystem", NIFParticleFixture.particleSystemSSE(dataRef: 7)),
            .init("NiPSysData", NIFParticleFixture.psysData(maxParticles: 8))
        ], strings: [flameName]))
    }

    @Test func aLitTorchHasItsFlame() throws {
        let file = try torch()
        let model = try file.model()
        #expect(model.meshes.count == 3)
        #expect(model.materials.map(\.shading.emissiveColor) == [Self.glow])
        #expect(try file.particleSystems().count == 1)
    }

    /// The shape below a child node of the root goes dark; the one on the root itself does not.
    @Test(arguments: ["TorchFire", "torchfire"])
    func aTorchThatIsOffKeepsOnlyItsStick(flameName: String) throws {
        var file = try torch(flameName: flameName)
        file.lightIsOff = true
        let model = try file.model()
        let colours = model.meshes.map { model.materials[$0.materialSlot].shading.emissiveColor }
        #expect(colours == [.zero, Self.glow])
        #expect(try file.particleSystems().isEmpty)
    }

    /// The quiver goes with all it holds: a shape and the particles.
    @Test func aLooseArrowLosesItsQuiver() throws {
        var file = try torch(flameName: "ArrowQuiver")
        file.ammunition = .pile(1)
        #expect(try file.model().meshes.count == 2)
        #expect(try file.particleSystems().isEmpty)
        file.ammunition = .pile(5)
        #expect(try file.model().meshes.count == 3)
    }

    @Test func aModelThatIsOffHasItsOwnCacheKey() {
        let lit = ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        var off = lit
        off.lightIsOff = true
        #expect(lit.isEmpty)
        #expect(!off.isEmpty)
        #expect(lit.cacheKey != off.cacheKey)
    }
}
