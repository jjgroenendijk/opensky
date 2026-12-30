// Worldspace parents and door owners for quest marker routes.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct PlacedRecordLookupWorldspacesTests {
    private static func ownerField(_ owner: UInt32, rank: Int32? = nil) -> Data {
        var xown = Data()
        xown.appendUInt32(owner)
        var fields = ESMFixture.field("XOWN", xown)
        if let rank {
            var xrnk = Data()
            xrnk.appendUInt32(UInt32(bitPattern: rank))
            fields += ESMFixture.field("XRNK", xrnk)
        }
        return fields
    }

    @Test
    func aCityWorldspaceHasTamrielAsItsTopParent() throws {
        let fixtures = try CellSceneFixture()
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup(
                    "WRLD",
                    contents: fixtures.worldRecord(
                        formID: 0x3C, editorID: "Tamriel"
                    ) + fixtures.worldRecord(formID: 0x500, editorID: "WhiterunWorld", parent: 0x3C)
                        + fixtures.worldRecord(formID: 0x600, editorID: "DLC2SolstheimWorld")
                )
        )
        let tree = PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [(
            "Skyrim.esm",
            plugin
        )]))
        .worldspaceTree()
        #expect(tree.topParent(of: "WhiterunWorld") == "Tamriel")
        #expect(tree.topParent(of: "DLC2SolstheimWorld") == "DLC2SolstheimWorld")
        #expect(tree.formID(of: "Tamriel") == FormID(0x3C))
        #expect(tree.editorID(of: FormID(0x500)) == "WhiterunWorld")
    }

    @Test
    func aWorldspaceIsFoundByItsEditorID() throws {
        let fixtures = try CellSceneFixture()
        let base = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup(
                    "WRLD", contents: fixtures.worldRecord(formID: 0x600, editorID: "SmallWorld")
                )
        )
        let mod = try ESMFile(
            data: ESMFixture.tes4(masters: ["Skyrim.esm"])
                + ESMFixture.topGroup(
                    "WRLD",
                    contents: fixtures.worldRecord(
                        formID: 0x600, editorID: "SmallWorld", flags: 0x40
                    )
                )
        )
        let lookup = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", base), ("Mod.esp", mod)])
        )
        // The last plugin wins the record.
        #expect(lookup.worldspace(editorID: "smallworld")?.flags.contains(.fixedDimensions) == true)
        #expect(lookup.worldspace(editorID: "GoneWorld") == nil)
    }

    /// The door's own owner wins; a door without one takes its cell's owner.
    @Test
    func aDoorTakesItsOwnOwnerOrElseItsCells() throws {
        let fixtures = try CellSceneFixture()
        let doors = fixtures.refrRecord(
            formID: 0x210, base: 0x100,
            teleport: TeleportFixture(door: 0x211, position: .zero, rotation: .zero),
            extraFields: Self.ownerField(0x7)
        ) + fixtures.refrRecord(
            formID: 0x211, base: 0x100,
            teleport: TeleportFixture(door: 0x210, position: .zero, rotation: .zero)
        )
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("CELL", contents: fixtures.interiorCellGroup(
                    formID: 0x1000, refs: doors, cellFields: Self.ownerField(0x900, rank: 2)
                ))
        )
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [(
            "Skyrim.esm",
            plugin
        )]))
        let key = { (id: UInt32) in ReferenceKey.plugin(name: "skyrim.esm", objectID: id) }
        let own = try #require(lookup.teleportDoor(key(0x210)))
        let cells = try #require(lookup.teleportDoor(key(0x211)))
        #expect(lookup.owner(of: own) == DoorOwner(owner: key(0x7), requiredRank: nil))
        #expect(lookup.owner(of: cells) == DoorOwner(owner: key(0x900), requiredRank: 2))
        #expect(lookup.referenceKey(of: FormID(0x210)) == key(0x210))
    }

    /// A door whose own record and cell name no zone takes its worldspace's.
    @Test
    func anExteriorDoorTakesItsWorldspacesEncounterZone() throws {
        let fixtures = try CellSceneFixture()
        var link = Data()
        link.appendUInt32(0x900)
        let world = ESMFixture.record(
            "WRLD", formID: 0x3C,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Tamriel"))
                + ESMFixture.field("XEZN", link)
        )
        let door = fixtures.refrRecord(
            formID: 0x210, base: 0x100,
            teleport: TeleportFixture(door: 0x211, position: .zero, rotation: .zero)
        )
        let cell = ESMFixture.record("CELL", formID: 0x3D, data: Data())
            + ESMFixture.childGroup(parent: 0x3D, groupType: 6, contents: ESMFixture.childGroup(
                parent: 0x3D, groupType: 8, contents: door
            ))
        let zone = ESMFixture.record("ECZN", formID: 0x900, data: ESMFixture.field(
            "DATA", Data(count: 8) + Data([0xFF, 30, 0, 0])
        ))
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("WRLD", contents: world + ESMFixture.childGroup(
                    parent: 0x3C, groupType: 1, contents: cell
                ))
                + ESMFixture.topGroup("ECZN", contents: zone)
        )
        let lookup = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
        let record = try #require(lookup.teleportDoor(
            .plugin(name: "skyrim.esm", objectID: 0x210)
        ))

        #expect(lookup.encounterZone(of: record)?.formID == FormID(0x900))
    }

    /// A persistent door's record is under the worldspace's persistent CELL, but the zone of
    /// the grid cell it stands in counts, as the lock gate reads it. A wrong block label does
    /// not hide the cell.
    @Test(arguments: [Int16(-1), 5])
    func aPersistentDoorTakesTheZoneOfTheGridCellItStandsIn(blockLabel: Int16) throws {
        let fixtures = try CellSceneFixture()
        let link = { (id: UInt32) in
            var data = Data()
            data.appendUInt32(id)
            return ESMFixture.field("XEZN", data)
        }
        let world = ESMFixture.record(
            "WRLD", formID: 0x3C,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Tamriel")) + link(0x900)
        )
        let door = fixtures.refrRecord(
            formID: 0x210, base: 0x100, position: [-100, 5000, 0],
            teleport: TeleportFixture(door: 0x211, position: .zero, rotation: .zero)
        )
        let persistent = ESMFixture.record("CELL", formID: 0x3D, flags: 0x400, data: Data())
            + ESMFixture.childGroup(parent: 0x3D, groupType: 6, contents: ESMFixture.childGroup(
                parent: 0x3D, groupType: 8, contents: door
            ))
        var grid = Data()
        grid.appendUInt32(UInt32(bitPattern: -1))
        grid.appendUInt32(1)
        grid.appendUInt32(0)
        let cell = ESMFixture.record(
            "CELL", formID: 0x3E, data: ESMFixture.field("XCLC", grid) + link(0x901)
        )
        let block = ESMFixture.exteriorBlock(
            x: blockLabel, y: 0, groupType: 4,
            contents: ESMFixture.exteriorBlock(x: blockLabel, y: 0, groupType: 5, contents: cell)
        )
        let zones = [UInt32(0x900), 0x901].reduce(into: Data()) { data, id in
            data += ESMFixture.record("ECZN", formID: id, data: ESMFixture.field(
                "DATA", Data(count: 8) + Data([0xFF, 30, 0, 0])
            ))
        }
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("WRLD", contents: world + ESMFixture.childGroup(
                    parent: 0x3C, groupType: 1, contents: persistent + block
                ))
                + ESMFixture.topGroup("ECZN", contents: zones)
        )
        let lookup = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
        let record = try #require(lookup.teleportDoor(
            .plugin(name: "skyrim.esm", objectID: 0x210)
        ))

        #expect(lookup.encounterZone(of: record)?.formID == FormID(0x901))

        // The cells need not be loaded to tell their location.
        let near = CellSceneLocation.exterior(CellCoordinate(x: -1, y: 1))
        let key = try #require(lookup.locationKey(at: near, worldspace: "Tamriel"))
        #expect(key.encounterZone == FormID(0x901) && key.worldspace == FormID(0x3C))
        let far = CellSceneLocation.exterior(CellCoordinate(x: 9, y: 9))
        #expect(lookup.locationKey(at: far, worldspace: "Tamriel")?.encounterZone
            == FormID(0x900))
        #expect(lookup.locationKey(at: far, worldspace: "GoneWorld") == nil)
    }
}
