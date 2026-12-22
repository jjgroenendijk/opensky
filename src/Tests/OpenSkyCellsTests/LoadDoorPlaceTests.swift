// The place name a load door takes from the regions, the cell, and the world at its arrival
// door. Synthetic records only.

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

struct LoadDoorPlaceTests {
    private static let house: UInt32 = 0x1000
    private static let insideDoor = FormID(0x300)
    private static let outsideDoor = FormID(0x200)
    /// In cell (6, -2). A load door belongs to the cell it stands in.
    private static let outside = SIMD3<Float>(26000, -6000, 100)

    @Test(.enabled(if: CellSceneFixture.hasDevice))
    func aDoorToAnExteriorShowsTheRegionAtItsArrivalDoor() throws {
        let door = try #require(try interior(regionName: "Whiterun Hold")
            .interactions[Self.insideDoor])
        #expect(door.name == "Whiterun Hold")
        #expect(door.arrival == LoadDoorArrival(
            worldspace: FormID(0x1A), cell: CellCoordinate(x: 6, y: -2), worldName: nil
        ))
    }

    @Test(.enabled(if: CellSceneFixture.hasDevice))
    func aDoorToAPlaceWithoutANameShowsWilderness() throws {
        let door = try #require(try interior(regionName: nil).interactions[Self.insideDoor])
        #expect(door.name == "Wilderness")
    }

    @Test(.enabled(if: CellSceneFixture.hasDevice))
    func aDoorWithATransitionNameShowsTheMessagesTitle() throws {
        var link = Data()
        link.appendUInt32(0x900)
        let door = { (title: String) in
            try #require(try interior(
                regionName: "Whiterun Hold", doorFields: ESMFixture.field("XTNM", link),
                messageTitle: title
            ).interactions[Self.insideDoor])
        }
        #expect(try door("Dragonsreach Jarl's Quarters").name == "Dragonsreach Jarl's Quarters")
        #expect(try door("Dragonsreach Jarl's Quarters").arrival == nil)
        #expect(try door("").name == "Whiterun Hold", "an empty title names nothing")
    }

    @Test(.enabled(if: CellSceneFixture.hasDevice))
    func aDoorWithoutItsFarDoorShowsNoName() throws {
        let fixture = try CellSceneFixture()
        let scene = try fixture.build(pluginData: fixture.plugin(
            temporaryRefs: fixture.refrRecord(
                formID: Self.outsideDoor.rawValue, base: 0x100, position: Self.outside,
                teleport: TeleportFixture(door: 0x999, position: .zero, rotation: .zero)
            ),
            modelBaseRecords: ["DOOR": fixture.modelBaseRecord(
                type: "DOOR", formID: 0x100, modelPath: nil, displayName: "Gate"
            )]
        ))
        let door = try #require(scene.interactions[Self.outsideDoor])
        #expect(door.name.isEmpty)
        #expect(!door.isUnnamed, "the base has a name, so the use key finds the door")
    }

    /// The place a door leads to does not make up for a base without a name.
    @Test(.enabled(if: CellSceneFixture.hasDevice))
    func aLoadDoorWithoutABaseNameStaysUnnamed() throws {
        let fixture = try CellSceneFixture()
        let scene = try fixture.build(pluginData: fixture.plugin(
            temporaryRefs: fixture.refrRecord(
                formID: Self.outsideDoor.rawValue, base: 0x100, position: Self.outside,
                teleport: TeleportFixture(door: 0x999, position: .zero, rotation: .zero)
            ),
            modelBaseRecords: ["DOOR": fixture.modelBaseRecord(
                type: "DOOR", formID: 0x100, modelPath: nil, displayName: nil
            )]
        ))
        #expect(scene.interactions[Self.outsideDoor]?.isUnnamed == true)
    }

    @Test(.enabled(if: CellSceneFixture.hasDevice))
    func aDoorToAnInteriorShowsTheCellsName() throws {
        let fixture = try CellSceneFixture()
        let scene = try fixture.build(pluginData: plugin(fixture, regionName: "Whiterun Hold"))
        let door = try #require(scene.interactions[Self.outsideDoor])
        #expect(door.name == "Breezehome")
        #expect(door.arrival == nil)
    }

    @Test(.enabled(if: CellSceneFixture.hasDevice))
    func anExteriorCellIsNamedByItsRegionsThenItself() throws {
        let fixture = try CellSceneFixture()
        #expect(try fixture.build(pluginData: plugin(fixture, regionName: "Whiterun Hold"))
            .placeName == "Whiterun Hold")
        #expect(try fixture.build(pluginData: plugin(fixture, regionName: nil))
            .placeName == "Riverwood")
        #expect(try interior(regionName: "Whiterun Hold").placeName == nil)
    }

    private func interior(
        regionName: String?, doorFields: Data = Data(), messageTitle: String = ""
    ) throws -> CellScene {
        let fixture = try CellSceneFixture()
        let device = try #require(CellSceneFixture.device)
        let builder = try fixture.makeBuilder(
            pluginData: plugin(
                fixture, regionName: regionName, doorFields: doorFields, messageTitle: messageTitle
            ),
            device: device
        )
        return try builder.interiorBuilder.buildInteriorScene(cellFormID: FormID(Self.house))
    }

    /// A house and cell (6, -2), "Riverwood" in region 0x800, joined by a door pair.
    private func plugin(
        _ fixture: CellSceneFixture, regionName: String?, doorFields: Data = Data(),
        messageTitle: String = ""
    ) -> Data {
        var regions = Data()
        regions.appendUInt32(0x800)
        return fixture.plugin(
            temporaryRefs: fixture.refrRecord(
                formID: Self.outsideDoor.rawValue, base: 0x100, position: Self.outside,
                teleport: TeleportFixture(
                    door: Self.insideDoor.rawValue, position: .zero, rotation: .zero
                )
            ),
            modelBaseRecords: [
                "DOOR": fixture.modelBaseRecord(
                    type: "DOOR", formID: 0x100, modelPath: nil, displayName: "Gate"
                ),
                "MESG": ESMFixture.record(
                    "MESG", formID: 0x900,
                    data: ESMFixture.field("DESC", ESMFixture.zstring("Body"))
                        + ESMFixture.field("FULL", ESMFixture.zstring(messageTitle))
                ),
                "REGN": region(mapName: regionName)
            ],
            cellExtraFields: ESMFixture.field("FULL", ESMFixture.zstring("Riverwood"))
                + ESMFixture.field("XCLR", regions),
            interiorRecords: fixture.interiorCellGroup(
                formID: Self.house,
                refs: fixture.refrRecord(
                    formID: Self.insideDoor.rawValue, base: 0x100,
                    teleport: TeleportFixture(
                        door: Self.outsideDoor.rawValue, position: Self.outside, rotation: .zero
                    ),
                    extraFields: doorFields
                ),
                cellFields: ESMFixture.field("FULL", ESMFixture.zstring("Breezehome"))
            )
        )
    }

    /// Region 0x800 of the fixture's world, a triangle round the outside door.
    private func region(mapName: String?) -> Data {
        var world = Data()
        world.appendUInt32(0x1A)
        var edge = Data()
        edge.appendUInt32(0)
        var points = Data()
        for (x, y) in [(20000, -10000), (32000, -10000), (26000, 0)] as [(Float, Float)] {
            points.appendFloat32(x)
            points.appendFloat32(y)
        }
        var fields = ESMFixture.field("WNAM", world) + ESMFixture.field("RPLI", edge)
            + ESMFixture.field("RPLD", points)
            + ESMFixture.field("RDAT", Data([4, 0, 0, 0, 0, 50, 0, 0]))
        if let mapName {
            fields += ESMFixture.field("RDMP", ESMFixture.zstring(mapName))
        }
        return ESMFixture.record("REGN", formID: 0x800, data: fields)
    }
}
