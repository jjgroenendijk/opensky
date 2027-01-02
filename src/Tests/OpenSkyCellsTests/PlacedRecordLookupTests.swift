// `Cell.Reset` flags a cell that is not loaded, so its place comes from the
// load order, not from the resident cells.

import Foundation
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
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
        for _ in 0 ..< 2 {
            #expect(lookup.worldspaceEditorID(holding: FormID(0x210)) == "RiftenWorld")
            #expect(lookup.interiorCell(holding: FormID(0x211)) == FormID(0x1234))
            #expect(lookup.interiorCell(holding: FormID(0x210)) == nil)
        }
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

    /// The last marker of a closed chain names the marker it leads back to.
    @Test(arguments: [(0x210 as UInt32?, 100 as Float?), (0x211, 200), (nil, nil), (0x299, nil)])
    func aClosedChainNamesWhereItLeadsBack(link: UInt32?, height: Float?) throws {
        func marker(_ id: UInt32, at height: Float, link: UInt32?) -> Data {
            var placement = Data()
            for value in [0, 0, height, 0, 0, 0] {
                placement.appendFloat32(value)
            }
            let links = link.map { ESMFixture.field("XLKR", ESMFixture.u32($0)) } ?? Data()
            return ESMFixture.record("REFR", formID: id, data: ESMFixture.field(
                "NAME", ESMFixture.u32(0x3B)
            ) + links + ESMFixture.field("DATA", placement))
        }
        let refs = marker(0x210, at: 100, link: 0x211) + marker(0x211, at: 200, link: 0x212)
            + marker(0x212, at: 300, link: link)
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup(
                "CELL", contents: fixtures.interiorCellGroup(formID: 0x1234, refs: refs)
            )
        )
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", plugin)]
        ))
        let markers = lookup.linkedPatrolMarkers(
            from: .plugin(name: "skyrim.esm", objectID: 0x210)
        )
        #expect(markers.map(\.point.z) == [100, 200, 300])
        #expect(markers.map { $0.leadsBackTo?.z } == [nil, nil, height])
        let none = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x299)
        #expect(lookup.linkedPatrolMarkers(from: none).isEmpty)
    }

    /// A heading marker and an idle marker ask for a facing. Only an idle marker's own
    /// radius does not count.
    @Test
    func aLinkedChainNamesWhatItsMarkersAsk() throws {
        func marker(_ id: UInt32, base: UInt32, radius: Float, link: UInt32?) -> Data {
            var range = Data()
            range.appendFloat32(radius)
            var fields = ESMFixture.field("NAME", ESMFixture.u32(base))
            fields += link.map { ESMFixture.field("XLKR", ESMFixture.u32($0)) } ?? Data()
            fields += ESMFixture.field("XRDS", range)
            return ESMFixture.record(
                "REFR", formID: id, data: fields + ESMFixture.field("DATA", Data(count: 24))
            )
        }
        let refs = marker(0x210, base: 0x34, radius: 0, link: 0x211)
            + marker(0x211, base: 0x3B, radius: 200, link: 0x212)
            + marker(0x212, base: 0x300, radius: 70, link: nil)
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("IDLM", contents: ESMFixture.record(
                    "IDLM", formID: 0x300, data: Data()
                ))
                + ESMFixture.topGroup("CELL", contents: fixtures.interiorCellGroup(
                    formID: 0x1234, refs: refs
                ))
        )
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", plugin)]
        ))
        let start = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x210)
        #expect(lookup.linkedPatrolMarkers(from: start) == [
            PatrolMarker(point: .zero, radius: 0, asksFacing: true),
            PatrolMarker(point: .zero, radius: 200, asksFacing: false),
            PatrolMarker(point: .zero, radius: 0, asksFacing: true)
        ])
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

extension PlacedRecordLookupTests {
    /// The scripts of a reference, and those of a base record by key and by FormID.
    @Test
    func theRecordsNameTheirScripts() throws {
        func vmad(_ name: String) -> Data {
            ESMFixture.field("VMAD", VMADFixture.payload(
                scripts: [.init(name, properties: [])]
            ))
        }
        let refs = fixtures.refrRecord(
            formID: 0x210, base: 0x101, extraFields: vmad("PlacedScript")
        ) + fixtures.refrRecord(formID: 0x211, base: 0x102)
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("MISC", contents: ESMFixture.record(
                    "MISC", formID: 0x101, data: vmad("BaseScript")
                ) + ESMFixture.record("MISC", formID: 0x102, data: Data()))
                + ESMFixture.topGroup("CELL", contents: fixtures.interiorCellGroup(
                    formID: 0x1234, refs: refs
                ))
        )
        let lookup = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
        func key(_ objectID: UInt32) -> ReferenceKey {
            .plugin(name: "skyrim.esm", objectID: objectID)
        }
        let entries = lookup.scriptedEntries(of: [key(0x210), key(0x211), .playerReference])
        #expect(entries.map(\.key) == [key(0x210)])
        #expect(lookup.scripts(ofBase: FormID(0x101)).map(\.name) == ["BaseScript"])
        #expect(lookup.scripts(ofBase: key(0x101)).map(\.name) == ["BaseScript"])
        #expect(lookup.scripts(ofBase: FormID(0x999)).isEmpty)
        #expect(lookup.scripts(ofBase: .player).isEmpty)
    }
}
