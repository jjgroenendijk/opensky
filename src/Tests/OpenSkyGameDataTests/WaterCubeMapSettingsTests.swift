// Which cube map water reflects (docs/skyrim/rendering/water.md#which-cube-map).

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

@Suite("Water cube map settings")
struct WaterCubeMapSettingsTests {
    @Test func theSettingNamesTheDefault() throws {
        let store = try GameSettingFixture.store(["sDefaultCubeMap": .text("Cubemaps\\Cave.dds")])
        let settings = WaterCubeMapSettings.resolve(store: store) { _ in "Cubemaps\\Cave.dds" }
        #expect(settings.defaultCubeMap == "Cubemaps\\Cave.dds")
        #expect(WaterCubeMapSettings.resolve(store: store) == .vanilla)
    }

    @Test func interiorWaterUsesTheCellMapThenTheDefault() {
        let settings = WaterCubeMapSettings.vanilla
        let any: (String) -> Bool = { _ in true }
        #expect(settings.cubeMap(
            cellMap: "Data\\Textures\\Cubemaps\\Ice_e.dds", worldspaceMap: "Sky.dds",
            isInterior: true, exists: any
        ) == "textures\\cubemaps\\ice_e.dds")
        #expect(settings.cubeMap(
            cellMap: nil, worldspaceMap: "Sky.dds", isInterior: true, exists: any
        ) == "textures\\cubemaps\\cavegreencube_e.dds")
    }

    @Test func exteriorWaterUsesTheWorldspaceMapOrNone() {
        let settings = WaterCubeMapSettings.vanilla
        let any: (String) -> Bool = { _ in true }
        #expect(settings.cubeMap(
            cellMap: "Cell.dds", worldspaceMap: "Cubemaps/Sky_e.dds", isInterior: false, exists: any
        ) == "textures\\cubemaps\\sky_e.dds")
        #expect(settings.cubeMap(
            cellMap: "Cell.dds", worldspaceMap: nil, isInterior: false, exists: any
        ) == nil)
    }

    @Test func aMissingFileGivesNoMap() {
        #expect(WaterCubeMapSettings.vanilla.cubeMap(
            cellMap: nil, worldspaceMap: nil, isInterior: true, exists: { _ in false }
        ) == nil)
    }
}
