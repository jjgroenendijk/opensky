// A ring over a load order whose LOD files are missing: the settings file decides the
// blocks, and each block whose mesh is missing counts as missing instead of failing.

import Foundation
import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyImageKernels
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTagsTesting
@testable import OpenSkyTerrain
import simd
import Testing

/// Land in the block at the world's middle alone.
nonisolated private final class FlatBlock: TerrainLODGenerating {
    func prepareTerrainBlocks(_: [DistantLODBlock]) {}

    func terrainBlock(_ block: DistantLODBlock) -> GeneratedTerrainBlock? {
        guard block.origin == CellCoordinate(x: 0, y: 0) else { return nil }
        let side = Float(block.level) * 4096
        let up = SIMD3<Float>(0, 0, 1)
        let mesh = Mesh(
            name: nil, transform: matrix_identity_float4x4,
            positions: [
                SIMD3(0, 0, 500), SIMD3(side, 0, 500), SIMD3(side, side, 500), SIMD3(0, side, 500)
            ],
            normals: Array(repeating: up, count: 4), tangents: [], bitangents: [],
            uvs: Array(repeating: .zero, count: 4), colors: [], indices: [0, 1, 2, 0, 2, 3],
            materialSlot: 0
        )
        let material = Material(
            diffuseTexture: nil, normalTexture: nil, uvOffset: .zero, uvScale: SIMD2(1, 1),
            alpha: 1, glossiness: 80, specularColor: .zero, specularStrength: 0,
            doubleSided: false, alphaBlend: false, alphaTestThreshold: nil
        )
        let pixel = DDSEncoder.rgba8888(DecodedImage(width: 1, height: 1, rgba: [9, 9, 9, 255]))
        return GeneratedTerrainBlock(
            model: Model(meshes: [mesh], materials: [material], skippedShapeCount: 0),
            diffuse: pixel, normal: pixel
        )
    }
}

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct DistantLODBuilderTests {
    nonisolated private static let device = MTLCreateSystemDefaultDevice()

    nonisolated private static var hasDevice: Bool {
        device != nil
    }

    private static func settings() -> Data {
        var data = Data()
        data.appendUInt16(UInt16(bitPattern: Int16(-96)))
        data.appendUInt16(UInt16(bitPattern: Int16(-96)))
        data.appendUInt32(256)
        data.appendUInt32(4)
        data.appendUInt32(32)
        return data
    }

    private static func builder(files: [String: Data]) throws -> DistantLODBuilder {
        let device = try #require(Self.device)
        let source = InMemoryFileSource(files: files)
        let textures = try TextureLibrary(fileSystem: source, device: device)
        return DistantLODBuilder(
            fileSystem: source,
            meshes: MeshLibrary(fileSystem: source, device: device, textures: textures),
            textures: textures,
            configurationStore: .fallback()
        )
    }

    @Test(.enabled(if: hasDevice)) func withoutSettingsTheWorldspaceHasNoLOD() throws {
        let builder = try Self.builder(files: [:])
        #expect(builder.area(worldspace: "Tamriel") == nil)
        #expect(throws: (any Error).self) {
            try builder.build(worldspace: "Tamriel", center: .init(x: 0, y: 0), hiddenCells: [])
        }
    }

    @Test(.enabled(if: hasDevice)) func everyMissingBlockCountsAsMissing() throws {
        let builder = try Self.builder(files: ["lodsettings\\tamriel.lod": Self.settings()])
        let area = try #require(builder.area(worldspace: "Tamriel"))
        #expect(area.width == 256)
        let scene = try builder.build(
            worldspace: "Tamriel", center: .init(x: 0, y: 0), hiddenCells: []
        )
        #expect(scene.blockCount == 0)
        #expect(scene.missingBlockCount > 0)
        #expect(scene.treeInstanceCount == 0)
    }

    @Test(.enabled(if: hasDevice)) func aCellThatSeesNoNodeAsksForNoBlock() throws {
        let builder = try Self.builder(files: ["lodsettings\\tamriel.lod": Self.settings()])
        let center = CellCoordinate(x: 0, y: 0)
        let blind = LODVisibilityInput(
            cell: center, own: Data(), neighbours: Array(repeating: Data(), count: 8)
        )
        let scene = try builder.build(
            worldspace: "Tamriel", center: center, hiddenCells: [], visibility: blind
        )
        #expect(scene.blockCount == 0)
        #expect(scene.missingBlockCount == 0, "no hidden block is even looked up")
    }

    /// The map's locked LOD looks up every block of the area; none has a file here.
    @Test(.enabled(if: hasDevice)) func theLockedLODCountsEveryMissingBlock() throws {
        let builder = try Self.builder(files: ["lodsettings\\tamriel.lod": Self.settings()])
        let scene = try builder.buildLocked(worldspace: "Tamriel")
        #expect(scene.blockCount == 0)
        #expect(scene.missingBlockCount == 64 + 256)
        #expect(scene.generatedTerrainBlockCount == 0)
    }

    /// One block with flat land at 500 gives the map camera its ground there, and only there.
    @Test(.enabled(if: hasDevice)) func theLockedLODKnowsItsLandHeight() throws {
        let builder = try Self.builder(files: ["lodsettings\\tamriel.lod": Self.settings()])
        let land = FlatBlock()
        let scene = try builder.buildLocked(worldspace: "Tamriel", terrain: land)
        #expect(scene.generatedTerrainBlockCount == 1)
        let brightened = scene.with(terrainLODBrightness: .identity)
        #expect(brightened.landHeight(at: SIMD2(4096, 8192)) == 500)
        #expect(brightened.landHeight(at: SIMD2(-4096, 8192)) == nil)
    }

    @Test func generatedKeysSitBesideTheVanillaFile() {
        let block = DistantLODBlock(
            kind: .terrain, level: 4, origin: CellCoordinate(x: 0, y: 4),
            path: "meshes\\terrain\\tamriel\\tamriel.4.0.4.btr", clipMask: nil
        )
        #expect(block.generatedMeshKey == "meshes\\terrain\\tamriel\\generated\\tamriel.4.0.4.btr")
        #expect(
            block.generatedDiffuseKey == "textures\\terrain\\tamriel\\generated\\tamriel.4.0.4.dds"
        )
        #expect(
            block.generatedNormalKey == "textures\\terrain\\tamriel\\generated\\tamriel.4.0.4_n.dds"
        )
        let bare = DistantLODBlock(
            kind: .objects, level: 4, origin: .init(x: 0, y: 0), path: "a.bto", clipMask: nil
        )
        #expect(bare.generatedMeshKey == "generated\\a.bto")
    }
}
