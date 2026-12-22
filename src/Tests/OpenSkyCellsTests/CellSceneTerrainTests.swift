// CellSceneBuilder terrain integration over synthetic fixtures only: a plugin
// whose target cell carries a compressed LAND record + an LTEX/TXST chain in a
// temp-dir VFS. Never extracted game files (AGENTS.md Legal & IP boundary).
// Needs a Metal device (RenderModel upload), gated like CellSceneBuilderTests.

import Foundation
import Metal
@testable import OpenSkyCells
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct CellSceneTerrainTests {
    private static let device = MTLCreateSystemDefaultDevice()
    private static var hasDevice: Bool {
        device != nil
    }

    private let dataURL: URL

    init() throws {
        dataURL = FileManager.default.temporaryDirectory
            .appending(path: "opensky-terrain-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dataURL, withIntermediateDirectories: true)
    }

    @Test(.enabled(if: Self.hasDevice)) func buildsTerrainFromLANDWithResolvedDiffuse() throws {
        // Only the resolved diffuse path carries bytes -> loads clean; a wrong
        // resolution would miss the file and bump missingTextureCount.
        try writeLooseFile("textures/landscape/dirt02.dds", Data([0, 1, 2, 3]))
        let scene = try build(pluginData: pluginWithLand(
            land: landFields(baseQuadrants: [0, 1, 2, 3], ltexFormID: 0x300),
            ltex: ltexRecord(formID: 0x300, textureSet: 0x400),
            txst: txstRecord(formID: 0x400, diffuse: "Landscape\\Dirt02.dds")
        ))
        // Four painted quadrants -> four terrain splat items, no layers.
        #expect(scene.summary.terrainQuadrantCount == 4)
        #expect(scene.renderScene.terrain.count == 4)
        #expect(scene.renderScene.opaque.isEmpty)
        #expect(scene.renderScene.alphaTested.isEmpty)
        // Key-path/closure forms trip SwiftFormat<->macro interplay; compare
        // flattened layer counts instead.
        #expect(scene.renderScene.terrain.flatMap(\.layerTextures).isEmpty)
        // Diffuse resolved via BTXT -> LTEX -> TXST and found in the VFS.
        #expect(scene.summary.textureCount == 1)
        #expect(scene.summary.missingTextureCount == 0)
        // Cell (6,-2) south-west corner sits at world (6*4096, -2*4096, 0);
        // the first quadrant's origin vertex lands there.
        let origin = scene.renderScene.terrain[0].modelMatrix * SIMD4<Float>(0, 0, 0, 1)
        #expect(SIMD3(origin.x, origin.y, origin.z) == SIMD3<Float>(24576, -8192, 0))
        let ground = try #require(scene.terrainHeightField?.sample(
            at: SIMD2<Float>(24576 + 64, -8192 + 64)
        ))
        #expect(ground.height == 0)
        #expect(ground.normal == SIMD3<Float>(0, 0, 1))
        // Weight stream covers the 17x17 quadrant grid, two float4 per vertex.
        #expect(scene.renderScene.terrain[0].weightsBuffer.length == 17 * 17 * 2 * 16)
    }

    @Test(.enabled(if: Self.hasDevice)) func childWorldWithoutLANDUsesTheParentLand() throws {
        // A city world (PNAM useLandData) has no LAND of its own; the parent's
        // flat LAND at height 0 must win over the child's -27000 default plane.
        var wnam = Data()
        wnam.appendUInt32(0x1A)
        var dnam = Data()
        dnam.appendFloat32(-27000)
        dnam.appendFloat32(-14000)
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("TamrielCity"))
            + ESMFixture.field("WNAM", wnam) + ESMFixture.field("PNAM", Data([0x01, 0]))
            + ESMFixture.field("DNAM", dnam)
        let child = ESMFixture.record("WRLD", formID: 0x1B, data: fields)
            + worldCells(world: 0x1B, cell: 0x2D, land: Data())
        let scene = try build(
            pluginData: pluginWithLand(
                land: landFields(baseQuadrants: [0, 1, 2, 3], ltexFormID: 0x300),
                childWorld: child
            ),
            worldspace: "TamrielCity"
        )
        let ground = try #require(scene.terrainHeightField?.sample(
            at: SIMD2<Float>(24576 + 64, -8192 + 64)
        ))
        #expect(ground.height == 0)
        #expect(scene.renderScene.terrain.count == 4)
    }

    @Test(.enabled(if: Self.hasDevice)) func hidesQuadrantsPerXCLCFlags() throws {
        // XCLC quad-flags 0x2 | 0x8 hide quadrants 1 and 3 -> two remain.
        let scene = try build(pluginData: pluginWithLand(
            land: landFields(baseQuadrants: [0, 1, 2, 3], ltexFormID: 0), quadFlags: 0x2 | 0x8
        ))
        #expect(scene.summary.terrainQuadrantCount == 2)
        #expect(scene.renderScene.terrain.count == 2)
        let hidden = scene.terrainHeightField?.sample(at: SIMD2<Float>(27576, -5192))
        #expect(hidden?.visibility == .hiddenQuadrant)
    }

    @Test(.enabled(if: Self.hasDevice)) func landWithEveryQuadrantHiddenStillCollides() throws {
        let scene = try build(pluginData: pluginWithLand(
            land: landFields(baseQuadrants: [0, 1, 2, 3], ltexFormID: 0), quadFlags: 0xF
        ))
        #expect(scene.renderScene.terrain.isEmpty)
        #expect(scene.terrainHeightField?.hasLandscape == true)
        #expect(scene.terrainHeightField?.sample(at: SIMD2<Float>(25000, -8000))?.isHidden == true)
    }

    @Test(.enabled(if: Self.hasDevice)) func resolvesATXTLayersInBlendOrder() throws {
        // Quadrant 0 carries two layers, written to disk in reverse layer
        // order; each resolves through its own LTEX -> TXST chain to a
        // distinct diffuse. Blend order = layer number (UESP LAND). Valid DDS
        // bytes so each upload keeps its path label (junk falls back to the
        // shared unlabeled placeholder).
        let dds = DDSFixture.file(format: .bc1, width: 4, height: 4, mipCount: 1)
        try writeLooseFile("textures/landscape/dirt02.dds", dds)
        try writeLooseFile("textures/landscape/grass01.dds", dds)
        try writeLooseFile("textures/landscape/rock01.dds", dds)
        let scene = try build(pluginData: pluginWithLand(
            land: landFields(baseQuadrants: [0], ltexFormID: 0x300, layers: [
                .init(quadrant: 0, layer: 1, ltexFormID: 0x302),
                .init(quadrant: 0, layer: 0, ltexFormID: 0x301)
            ]),
            ltex: ltexRecord(formID: 0x300, textureSet: 0x400)
                + ltexRecord(formID: 0x301, textureSet: 0x401)
                + ltexRecord(formID: 0x302, textureSet: 0x402),
            txst: txstRecord(formID: 0x400, diffuse: "Landscape\\Dirt02.dds")
                + txstRecord(formID: 0x401, diffuse: "Landscape\\Grass01.dds")
                + txstRecord(formID: 0x402, diffuse: "Landscape\\Rock01.dds")
        ))
        #expect(scene.summary.terrainLayerCount == 2)
        #expect(scene.summary.terrainLayerSkipCount == 0)
        #expect(scene.summary.missingTextureCount == 0)
        let quadrant0 = try #require(scene.renderScene.terrain.first)
        // Layer number 0 (grass) blends before layer number 1 (rock).
        #expect(quadrant0.layerTextures.map(\.label) == [
            "textures\\landscape\\grass01.dds", "textures\\landscape\\rock01.dds"
        ])
    }

    @Test(.enabled(if: Self.hasDevice)) func dropsLayerWithBrokenLTEXChain() throws {
        // The layer's LTEX FormID resolves to no record -> layer dropped +
        // counted, terrain still draws with the base alone.
        let scene = try build(pluginData: pluginWithLand(
            land: landFields(baseQuadrants: [0], ltexFormID: 0, layers: [
                .init(quadrant: 0, layer: 0, ltexFormID: 0x999)
            ])
        ))
        #expect(scene.summary.terrainQuadrantCount == 4)
        #expect(scene.summary.terrainLayerCount == 0)
        #expect(scene.summary.terrainLayerSkipCount == 1)
        // Key-path/closure forms trip SwiftFormat<->macro interplay; compare
        // flattened layer counts instead.
        #expect(scene.renderScene.terrain.flatMap(\.layerTextures).isEmpty)
    }

    @Test(.enabled(if: Self.hasDevice)) func rebuildKeepsResolvedAndBrokenLayers() throws {
        // The second build reads the cached LTEX -> TXST keys, broken one included.
        let dds = DDSFixture.file(format: .bc1, width: 4, height: 4, mipCount: 1)
        try writeLooseFile("textures/landscape/grass01.dds", dds)
        let scene = try build(pluginData: pluginWithLand(
            land: landFields(baseQuadrants: [0], ltexFormID: 0, layers: [
                .init(quadrant: 0, layer: 0, ltexFormID: 0x301),
                .init(quadrant: 0, layer: 1, ltexFormID: 0x999)
            ]),
            ltex: ltexRecord(formID: 0x301, textureSet: 0x401),
            txst: txstRecord(formID: 0x401, diffuse: "Landscape\\Grass01.dds")
        ), passes: 2)
        #expect(scene.summary.terrainLayerCount == 1)
        #expect(scene.summary.terrainLayerSkipCount == 1)
        let quadrant0 = try #require(scene.renderScene.terrain.first)
        #expect(quadrant0.layerTextures.map(\.label) == ["textures\\landscape\\grass01.dds"])
    }

    @Test(.enabled(if: Self.hasDevice)) func fallbackPlaneAtDNAMWhenNoLAND() throws {
        // No LAND, WRLD carries DNAM default land height -27000 -> one plane.
        let scene = try build(pluginData: pluginWithLand(land: Data(), defaultLandHeight: -27000))
        #expect(scene.summary.terrainQuadrantCount == 1)
        let bounds = try #require(scene.bounds)
        #expect(bounds.min.z == -27000)
        #expect(bounds.max.z == -27000)
        #expect(scene.terrainHeightField?.sample(at: SIMD2<Float>(25000, -8000))?.height == -27000)
    }

    @Test(.enabled(if: Self.hasDevice)) func noTerrainWhenNoLANDAndNoDNAM() throws {
        // A cell with no LAND and a DNAM-less WRLD draws no ground.
        let scene = try build(pluginData: pluginWithLand(land: Data()))
        #expect(scene.summary.terrainQuadrantCount == 0)
        #expect(scene.renderScene.drawCount == 0)
        #expect(scene.terrainHeightField == nil)
    }

    @Test(.enabled(if: Self.hasDevice)) func worldWithoutLandscapeOnlyCollides() throws {
        // WRLD DATA 0x10: the LAND is not drawn, and the DNAM plane is not used.
        let scene = try build(pluginData: pluginWithLand(
            land: landFields(baseQuadrants: [0, 1, 2, 3], ltexFormID: 0),
            defaultLandHeight: -27000,
            worldFlags: 0x10
        ))
        #expect(scene.summary.terrainQuadrantCount == 0)
        #expect(scene.renderScene.terrain.isEmpty)
        #expect(scene.terrainHeightField?.hasLandscape == false)
        #expect(scene.terrainHeightField?.sample(at: SIMD2<Float>(25000, -8000))?.height == 0)
        let bare = try build(pluginData: pluginWithLand(
            land: Data(), defaultLandHeight: -27000, worldFlags: 0x10
        ))
        #expect(bare.terrainHeightField == nil)
    }

    @Test(.enabled(if: Self.hasDevice)) func retainsGrassPlacementsWithCellLifetime() throws {
        let plugin = pluginWithLand(
            land: landFields(baseQuadrants: [0, 1, 2, 3], ltexFormID: 0x300),
            ltex: ltexRecord(formID: 0x300, textureSet: 0, grasses: [0x500]),
            grass: grassRecord(formID: 0x500)
        )
        let first = try build(pluginData: plugin)
        let second = try build(pluginData: plugin)
        #expect(first.grassPlacements == second.grassPlacements)
        #expect(first.grassPlacements.count == 4096)
        #expect(first.summary.grassPlacementCount == 4096)
        #expect(first.summary.grassTypeCount == 1)
        #expect(first.summary.grassTypeSkipCount == 0)

        let disabled = try build(pluginData: pluginWithLand(
            land: landFields(baseQuadrants: [0, 1, 2, 3], ltexFormID: 0x300),
            ltex: ltexRecord(formID: 0x300, textureSet: 0, grasses: [0x500]),
            grass: grassRecord(formID: 0x500),
            worldFlags: 0x80
        ))
        #expect(disabled.grassPlacements.isEmpty)
        #expect(disabled.summary.grassTypeCount == 0)
    }

    /// The warm-up of a cell asks for the grass its land textures list, as the game loads
    /// grass textures when it queues the land.
    @Test(.enabled(if: Self.hasDevice)) func warmupListsTheGrassOfTheLandTextures() throws {
        let device = try #require(Self.device)
        let vfs = VirtualFileSystem(dataURL: dataURL, archiveURLs: [])
        let textures = try TextureLibrary(fileSystem: vfs, device: device)
        let builder = try CellSceneBuilder(
            file: ESMFile(data: pluginWithLand(
                land: landFields(baseQuadrants: [0, 1, 2, 3], ltexFormID: 0x300),
                ltex: ltexRecord(formID: 0x300, textureSet: 0, grasses: [0x500]),
                grass: grassRecord(formID: 0x500)
            )),
            meshes: MeshLibrary(fileSystem: vfs, device: device, textures: textures),
            textures: textures,
            fileSystem: vfs
        )
        let plan = builder.warmupPlan(
            for: [CellCoordinate(x: 6, y: -2)], worldspaceEditorID: "Tamriel"
        )
        #expect(plan.meshes == ["meshes\\grass.nif"])
    }
}

/// Fixture builders + harness in an extension to keep the test body small.
extension CellSceneTerrainTests {
    private func writeLooseFile(_ relativePath: String, _ contents: Data) throws {
        let url = dataURL.appending(path: relativePath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try contents.write(to: url)
    }

    /// One synthetic ATXT+VTXT layer for `landFields`.
    private struct LayerFixture {
        let quadrant: UInt8
        let layer: Int16
        let ltexFormID: UInt32
    }

    /// LAND field payload: flat VHGT (heights all 0), one BTXT per quadrant
    /// pointing at `ltexFormID`, plus one ATXT+VTXT pair per layer spec (VTXT
    /// paints vertex 0 at opacity 1). `pluginWithLand` wraps it in a
    /// compressed record, matching real LAND on disk (zlib, flag bit 18).
    private func landFields(
        baseQuadrants: [UInt8],
        ltexFormID: UInt32,
        layers: [LayerFixture] = []
    ) -> Data {
        var vhgt = Data()
        vhgt.appendFloat32(0) // anchor
        vhgt.append(contentsOf: [UInt8](repeating: 0, count: 33 * 33))
        vhgt.append(contentsOf: [0, 0, 0])
        var data = Data()
        data.appendUInt32(0x7) // heights, colours, and texture layers
        var fields = ESMFixture.field("DATA", data) + ESMFixture.field("VHGT", vhgt)
        for quadrant in baseQuadrants {
            var btxt = Data()
            btxt.appendUInt32(ltexFormID)
            btxt.append(quadrant)
            btxt.append(0)
            btxt.appendUInt16(0)
            fields += ESMFixture.field("BTXT", btxt)
        }
        for layer in layers {
            var atxt = Data()
            atxt.appendUInt32(layer.ltexFormID)
            atxt.append(layer.quadrant)
            atxt.append(0)
            atxt.appendUInt16(UInt16(bitPattern: layer.layer))
            fields += ESMFixture.field("ATXT", atxt)
            var vtxt = Data()
            vtxt.appendUInt16(0) // position: quadrant SW vertex
            vtxt.appendUInt16(0)
            vtxt.appendFloat32(1)
            fields += ESMFixture.field("VTXT", vtxt)
        }
        return fields
    }

    private func ltexRecord(
        formID: UInt32,
        textureSet: UInt32,
        grasses: [UInt32] = []
    ) -> Data {
        var tnam = Data()
        tnam.appendUInt32(textureSet)
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("LTEX\(formID)"))
            + ESMFixture.field("TNAM", tnam)
        for grass in grasses {
            var gnam = Data()
            gnam.appendUInt32(grass)
            fields += ESMFixture.field("GNAM", gnam)
        }
        return ESMFixture.record("LTEX", formID: formID, data: fields)
    }

    private func grassRecord(formID: UInt32) -> Data {
        var data = Data()
        data.append(100) // density
        data.append(0) // minimum slope
        data.append(90) // maximum slope
        data.append(0)
        data.appendUInt16(0)
        data.appendUInt16(0)
        data.appendUInt32(0)
        data.appendFloat32(64) // position range -> 4x4 candidates per 256-unit patch
        data.appendFloat32(0)
        data.appendFloat32(0)
        data.appendFloat32(1)
        data.append(0)
        data.append(contentsOf: [0, 0, 0])
        let fields = ESMFixture.field("MODL", ESMFixture.zstring("grass.nif"))
            + ESMFixture.field("DATA", data)
        return ESMFixture.record("GRAS", formID: formID, data: fields)
    }

    private func txstRecord(formID: UInt32, diffuse: String) -> Data {
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("TXST\(formID)"))
            + ESMFixture.field("TX00", ESMFixture.zstring(diffuse))
        return ESMFixture.record("TXST", formID: formID, data: fields)
    }

    /// Plugin whose target cell carries a LAND record (compressed) in its
    /// temporary-children group, plus optional LTEX/TXST top groups the base
    /// texture resolves through and a WRLD DNAM default land height. Empty
    /// `land` -> no LAND record (fallback-plane path).
    private func pluginWithLand(
        land: Data,
        ltex: Data = Data(),
        txst: Data = Data(),
        grass: Data = Data(),
        quadFlags: UInt32 = 0,
        defaultLandHeight: Float? = nil,
        worldFlags: UInt8 = 0,
        grid: (x: Int32, y: Int32) = (6, -2),
        childWorld: Data = Data()
    ) -> Data {
        let worldFormID: UInt32 = 0x1A
        let worldChildren = worldCells(
            world: worldFormID, cell: 0x2B, land: land, quadFlags: quadFlags, grid: grid
        )
        var worldFields = ESMFixture.field("EDID", ESMFixture.zstring("Tamriel"))
        if worldFlags != 0 {
            worldFields += ESMFixture.field("DATA", Data([worldFlags]))
        }
        if let defaultLandHeight {
            var dnam = Data()
            dnam.appendFloat32(defaultLandHeight)
            dnam.appendFloat32(-14000) // default water height, unused here
            worldFields += ESMFixture.field("DNAM", dnam)
        }
        let wrld = ESMFixture.record("WRLD", formID: worldFormID, data: worldFields)
        return ESMFixture.tes4()
            + ESMFixture.topGroup("WRLD", contents: wrld + worldChildren + childWorld)
            + ESMFixture.topGroup("LTEX", contents: ltex)
            + ESMFixture.topGroup("TXST", contents: txst)
            + ESMFixture.topGroup("GRAS", contents: grass)
            + ESMFixture.topGroup("STAT", contents: Data())
    }

    /// The world's cell children group: one exterior cell with an optional LAND.
    private func worldCells(
        world: UInt32, cell cellFormID: UInt32, land: Data, quadFlags: UInt32 = 0,
        grid: (x: Int32, y: Int32) = (6, -2)
    ) -> Data {
        var cellFields = ESMFixture.field("EDID", ESMFixture.zstring("TestCell\(cellFormID)"))
        var xclc = Data()
        xclc.appendUInt32(UInt32(bitPattern: grid.x))
        xclc.appendUInt32(UInt32(bitPattern: grid.y))
        xclc.appendUInt32(quadFlags)
        cellFields += ESMFixture.field("XCLC", xclc)
        let cell = ESMFixture.record("CELL", formID: cellFormID, data: cellFields)
        let landRecordBytes = land.isEmpty
            ? Data()
            : ESMFixture.compressedRecord("LAND", formID: cellFormID + 1, fieldData: land)
        let children = ESMFixture.childGroup(
            parent: cellFormID, groupType: 9, contents: landRecordBytes
        )
        let cellChildren = ESMFixture.childGroup(
            parent: cellFormID, groupType: 6, contents: children
        )
        let subBlock = ESMFixture.exteriorBlock(
            x: Int16(grid.x >> 3), y: Int16(grid.y >> 3),
            groupType: 5, contents: cell + cellChildren
        )
        let block = ESMFixture.exteriorBlock(
            x: Int16(grid.x >> 5), y: Int16(grid.y >> 5), groupType: 4, contents: subBlock
        )
        return ESMFixture.childGroup(parent: world, groupType: 1, contents: block)
    }

    private func build(
        pluginData: Data, worldspace: String = "Tamriel", passes: Int = 1
    ) throws -> CellScene {
        let device = try #require(Self.device)
        let vfs = VirtualFileSystem(dataURL: dataURL, archiveURLs: [])
        let textures = try TextureLibrary(fileSystem: vfs, device: device)
        let meshes = MeshLibrary(fileSystem: vfs, device: device, textures: textures)
        let builder = try CellSceneBuilder(
            file: ESMFile(data: pluginData),
            meshes: meshes,
            textures: textures
        )
        var scene = try builder.buildScene(worldspaceEditorID: worldspace, gridX: 6, gridY: -2)
        for _ in 1 ..< passes {
            scene = try builder.buildScene(worldspaceEditorID: worldspace, gridX: 6, gridY: -2)
        }
        return scene
    }
}
