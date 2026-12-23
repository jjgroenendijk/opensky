// An interior lit only by its lighting template, and the lamps it places. Layouts:
// UESP CELL and LGTM pages; docs/skyrim/formats/records.md. Synthetic plugin only.

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct CellSceneBuilderLightingTemplateTests: CellSceneBuilderFixture {
    let dataURL: URL
    private let room: UInt32 = 0x5000

    init() throws {
        dataURL = try Self.makeDataDirectory()
    }

    private func template(formID: UInt32) -> Data {
        ESMFixture.record("LGTM", formID: formID, data: ESMFixture.field(
            "EDID", ESMFixture.zstring("RoomTemplate")
        ) + ESMFixture.field("DATA", ESMFixture.cellLightingData(inherits: 0)))
    }

    private func buildRoom(templateID: UInt32) throws -> CellScene {
        try writeLooseFile("meshes/arch/wall.nif", unitNIF())
        var ltmp = Data()
        ltmp.appendUInt32(templateID)
        let device = try #require(Self.device)
        let builder = try makeBuilder(
            pluginData: plugin(
                statRecords: statRecord(formID: 0x100, modelPath: "arch\\wall.nif"),
                modelBaseRecords: ["LGTM": template(formID: 0x600)],
                interiorRecords: interiorCellGroup(
                    formID: room,
                    refs: refrRecord(formID: 0x300, base: 0x100),
                    cellFields: ESMFixture.field("LTMP", ltmp)
                )
            ),
            device: device
        )
        return try builder.interiorBuilder.buildInteriorScene(cellFormID: FormID(room))
    }

    @Test(.enabled(if: Self.hasDevice)) func aRoomWithoutItsOwnLightUsesTheTemplate() throws {
        let lighting = try #require(try buildRoom(templateID: 0x600).renderScene.lighting)
        #expect(lighting.ambientColor == SIMD3<Float>(10, 20, 30) / 255)
        #expect(lighting.fog != nil)
    }

    @Test(.enabled(if: Self.hasDevice)) func aMissingTemplateLeavesTheRoomUnlit() throws {
        #expect(try buildRoom(templateID: 0x601).renderScene.lighting == nil)
    }

    /// The sky of an interior with both sky flags, after `outdoors`. World 0x3D has a lighting
    /// template, and 0x3E also the "no sky" flag.
    private func skyMode(after outdoors: String?) throws -> CellSkyMode {
        let link = ESMFixture.field("LTMP", Data([0x00, 0x06, 0x00, 0x00]))
        let worlds = [
            (UInt32(0x3D), "Dome", UInt8(0)), (0x3E, "Dark", 0x20)
        ].map { id, name, flags in
            ESMFixture.record(
                "WRLD", formID: id,
                data: ESMFixture.field("EDID", ESMFixture.zstring(name)) + link
                    + ESMFixture.field("DATA", Data([flags]))
            )
        }
        let device = try #require(Self.device)
        let flags: Cell.Flags = [.showSky, .useSkyLighting]
        let builder = try makeBuilder(
            pluginData: plugin(
                extraWorldRecords: worlds.reduce(Data(), +),
                interiorRecords: interiorCellGroup(
                    formID: room, refs: Data(), cellFlags: flags.rawValue
                )
            ),
            device: device
        )
        var state = WorldStateSnapshot.empty
        state.lastOutdoorWorldspace = outdoors
        return try builder.interiorBuilder
            .buildInteriorScene(cellFormID: FormID(room), state: state).skyMode
    }

    @Test(.enabled(if: Self.hasDevice)) func skyLightingFollowsTheLastWorldOutdoors() throws {
        #expect(try skyMode(after: nil) == .full)
        #expect(try skyMode(after: "Tamriel") == .full)
        #expect(try skyMode(after: "dome") == .dome)
        #expect(try skyMode(after: "Dark") == .none)
    }
}
