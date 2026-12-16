// The cell warm-up and the map LOD through the build runner's provider: a cell with no
// references gives an empty plan and sends no read hints.

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyWorldTesting
import Testing

struct CellSceneBuilderWarmupTests {
    @Test(.enabled(if: CellSceneBuilderTests.hasDevice))
    func aCellWithoutReferencesWarmsNoFiles() throws {
        let fixtures = try CellSceneBuilderTests()
        let device = try #require(CellSceneBuilderTests.device)
        let builder = try fixtures.makeBuilder(pluginData: fixtures.plugin(), device: device)
        let empty = CellCoordinate(x: 40, y: 40)

        #expect(builder.warmUp(cells: [empty], worldspaceEditorID: "Tamriel").fileCount == 0)
        BuilderCellSceneProvider(builder: builder, worldspaceEditorID: "Tamriel")
            .warmUp(cells: [empty])
        builder.warmupReader.waitUntilIdle()
    }

    /// A world without a `.lod` settings file has no map LOD: the build fails.
    @Test(.enabled(if: CellSceneBuilderTests.hasDevice))
    func aWorldWithoutLODSettingsFailsTheMapLOD() throws {
        let fixtures = try CellSceneBuilderTests()
        let device = try #require(CellSceneBuilderTests.device)
        let builder = try fixtures.makeBuilder(pluginData: fixtures.plugin(), device: device)
        let provider = BuilderCellSceneProvider(builder: builder, worldspaceEditorID: "Tamriel")
        #expect(throws: VFSError.self) {
            try provider.buildMapLOD(worldspaceEditorID: "Tamriel")
        }
    }
}
