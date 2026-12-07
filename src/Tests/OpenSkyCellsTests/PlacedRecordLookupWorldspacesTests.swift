// Worldspace parents and door owners for quest marker routes.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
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
}
