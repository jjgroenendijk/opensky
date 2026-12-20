// The cell flag that allows or forbids fast travel, read the opposite way indoors and
// outside (docs/skyrim/ui/world-map.md#fast-travel). Synthetic fixtures only.

import Foundation
import OpenSkyCells
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldTesting
import Testing

extension CellSceneBuilderTests {
    @Test(.enabled(if: Self.hasDevice)) func anExteriorForbidsTravelByItsCellOrWorldFlag() throws {
        let open = try build(pluginData: plugin())
        let cellFlag = try build(pluginData: plugin(cellFlags: Cell.Flags.fastTravel.rawValue))
        let worldFlag = try build(pluginData: plugin(
            worldFlags: Worldspace.Flags.noFastTravel.rawValue
        ))
        #expect(!open.forbidsFastTravel)
        #expect(cellFlag.forbidsFastTravel)
        #expect(worldFlag.forbidsFastTravel)
    }

    @Test(.enabled(if: Self.hasDevice)) func anInteriorAllowsTravelOnlyWithItsFlag() throws {
        let device = try #require(Self.device)
        func scene(flags: UInt16) throws -> CellScene {
            let bytes = plugin(interiorRecords: interiorCellGroup(
                formID: 0x1000, refs: Data(), cellFlags: flags
            ))
            return try makeBuilder(pluginData: bytes, device: device)
                .interiorBuilder.buildInteriorScene(cellFormID: FormID(0x1000))
        }
        #expect(try scene(flags: 0).forbidsFastTravel)
        #expect(try !scene(flags: Cell.Flags.fastTravel.rawValue).forbidsFastTravel)
    }
}
