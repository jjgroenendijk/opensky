// `Cell.Reset` flags a cell that is not loaded, so its place comes from the
// load order, not from the resident cells.

import Foundation
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct PlacedRecordLookupTests {
    private let fixtures: CellSceneFixture

    init() throws {
        fixtures = try CellSceneFixture()
    }

    @Test
    func aCellNamesItsGridOrItsInterior() throws {
        let exterior = try ESMFile(data: fixtures.plugin(grid: (7, -8)))
        let interior = try ESMFile(
            data: ESMFixture.tes4(masters: ["Skyrim.esm"])
                + ESMFixture.topGroup("CELL", contents: fixtures.interiorCellGroup(
                    formID: 0x1234, refs: fixtures.refrRecord(formID: 0x210, base: 0x100)
                ))
        )
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", exterior), ("Mod.esp", interior)]
        ))
        #expect(lookup.location(ofCell: FormID(0x2B)) == .exterior(CellCoordinate(x: 7, y: -8)))
        #expect(lookup.location(ofCell: FormID(0x1234)) == .interior(FormID(0x1234)))
        #expect(lookup.location(ofCell: FormID(0x210)) == nil)
        #expect(lookup.location(ofCell: FormID(0x9999)) == nil)
    }

    /// Each side of a load door stores the other side's arrival, so the spot behind a door
    /// comes from its partner's `XTEL`.
    @Test
    func aDoorLeadsToTheArrivalItsPartnerStores() throws {
        let arrival = SIMD3<Float>(10, 20, 30)
        let refs = fixtures.refrRecord(
            formID: 0x210, base: 0x100,
            teleport: TeleportFixture(door: 0x211, position: SIMD3(1, 2, 3), rotation: .zero)
        ) + fixtures.refrRecord(
            formID: 0x211, base: 0x100,
            teleport: TeleportFixture(door: 0x210, position: arrival, rotation: .zero)
        ) + fixtures.refrRecord(formID: 0x212, base: 0x101)
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup(
                    "STAT",
                    contents: ESMFixture.record("STAT", formID: 0x101, data: Data())
                )
                + ESMFixture.topGroup(
                    "CELL",
                    contents: fixtures.interiorCellGroup(formID: 0x1234, refs: refs)
                )
        )
        let index = LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        let lookup = PlacedRecordLookup(index: index)
        let door = try #require(index.record(withFormID: FormID(0x210)))
            .decode(PlacedReference.init(record:))
        let plain = try #require(index.record(withFormID: FormID(0x212)))
            .decode(PlacedReference.init(record:))
        #expect(lookup.arrival(through: door)?.position == arrival)
        #expect(lookup.arrival(through: plain) == nil)
        #expect(lookup.recordType(ofBase: FormID(0x101)) == "STAT")
        #expect(lookup.recordType(ofBase: FormID(0x9999)) == nil)
    }

    @Test
    func aRecordNamesTheWorldspaceThatHoldsIt() throws {
        let exterior = try ESMFile(data: fixtures.plugin(
            worldspaceEditorID: "RiftenWorld",
            temporaryRefs: fixtures.refrRecord(formID: 0x210, base: 0x100)
        ))
        let interior = try ESMFile(
            data: ESMFixture.tes4(masters: ["Skyrim.esm"])
                + ESMFixture.topGroup("CELL", contents: fixtures.interiorCellGroup(
                    formID: 0x1234, refs: fixtures.refrRecord(formID: 0x211, base: 0x100)
                ))
        )
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", exterior), ("Mod.esp", interior)]
        ))
        #expect(lookup.worldspaceEditorID(holding: FormID(0x210)) == "RiftenWorld")
        #expect(lookup.worldspaceEditorID(holding: FormID(0x211)) == nil)
        #expect(lookup.worldspaceEditorID(holding: FormID(0x9999)) == nil)
        #expect(lookup.cellFormID(holding: FormID(0x210)) != nil)
        #expect(lookup.worldFormID(holding: FormID(0x210)) != nil)
        #expect(lookup.cellFormID(holding: FormID(0x9999)) == nil)
        #expect(lookup.worldFormID(holding: FormID(0x9999)) == nil)
    }

    @Test
    func aLoadDoorNamesItsSpaceItsPartnerAndItsCost() throws {
        let plugin = try ESMFile(data: fixtures.doorPairPlugin(minimalUse: true))
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [(
            "Skyrim.esm",
            plugin
        )]))
        let key = { (id: UInt32) in ReferenceKey.plugin(name: "skyrim.esm", objectID: id) }
        let door = try #require(lookup.teleportDoor(key(0x210)))
        #expect(door.space == .interior(FormID(0x1000)))
        #expect(door.destination == key(0x211))
        #expect(door.isMinimalUse)
        #expect(lookup.teleportDoor(key(0x212)) == nil)
        #expect(lookup.placedSpace(of: key(0x212)) == .interior(FormID(0x2000)))
        #expect(lookup.placedSpace(of: .player) == nil)
    }

    /// A chain of links gives every point, and the Sky Markers with their walk yaw.
    @Test
    func aLinkedChainNamesItsSkyMarkers() throws {
        func fields(_ height: Float, link: UInt32?) -> Data {
            var placement = Data()
            for value in [0, 0, height, 0, 0, Float.pi / 2] {
                placement.appendFloat32(value)
            }
            return ESMFixture.field("NAME", ESMFixture.u32(0x34))
                + (link.map { ESMFixture.field("XLKR", ESMFixture.u32($0)) } ?? Data())
                + ESMFixture.field("DATA", placement)
        }
        let refs = ESMFixture.record(
            "REFR", formID: 0x210, flags: 0x2000, data: fields(900, link: 0x211)
        ) + ESMFixture.record("REFR", formID: 0x211, data: fields(100, link: nil))
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup(
                "CELL", contents: fixtures.interiorCellGroup(formID: 0x1234, refs: refs)
            )
        )
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", plugin)]
        ))
        let start = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x210)
        #expect(lookup.linkedChain(from: start) == [SIMD3(0, 0, 900), SIMD3(0, 0, 100)])
        #expect(lookup.linkedSkyMarkers(from: start)
            == [SkyMarker(point: SIMD3(0, 0, 900), yaw: 0)])
    }

    /// An activator's `KNAM` is the keyword an actor needs to set off its trigger.
    @Test
    func anActivatorNamesItsTriggerKeyword() throws {
        let refs = fixtures.refrRecord(formID: 0x210, base: 0x300)
            + fixtures.refrRecord(formID: 0x211, base: 0x301)
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("ACTI", contents: ESMFixture.recordBytes(
                    "ACTI", formID: 0x300, fields: [("KNAM", ESMFixture.u32(0x400))]
                ))
                + ESMFixture.topGroup(
                    "STAT",
                    contents: ESMFixture.record("STAT", formID: 0x301, data: Data())
                )
                + ESMFixture.topGroup(
                    "CELL",
                    contents: fixtures.interiorCellGroup(formID: 0x1234, refs: refs)
                )
        )
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", plugin)]
        ))
        let key = { (id: UInt32) in ReferenceKey.plugin(name: "skyrim.esm", objectID: id) }
        #expect(lookup.activatorKeyword(for: key(0x210)) == FormID(0x400))
        #expect(lookup.activatorKeyword(for: key(0x211)) == nil)
        #expect(lookup.activatorKeyword(for: key(0x999)) == nil)
    }
}
