// Interaction text and suppression fields on synthetic model-base records.

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

extension RecordDecoderTests {
    @Test func decodesModelBaseForEachSupportedType() throws {
        for type in ["MSTT", "TREE", "FURN", "ACTI", "CONT", "DOOR"] {
            let fields = ESMFixture.field("EDID", ESMFixture.zstring("Some\(type)"))
                + ESMFixture.field("FULL", ESMFixture.zstring("\(type) Name"))
                + ESMFixture.field("MODL", ESMFixture.zstring("Meshes\\\(type)\\thing.nif"))
            let base = try ModelBase(
                record: record(ESMFixture.record(type, formID: 0x77, data: fields))
            )
            #expect(base.formID == FormID(0x77))
            #expect(base.recordType == FourCC(code: type))
            #expect(base.editorID == "Some\(type)")
            #expect(base.name == .inline("\(type) Name"))
            #expect(base.modelPath == "Meshes\\\(type)\\thing.nif")
        }
    }

    @Test func modelBaseWithoutModelIsMarker() throws {
        let base = try ModelBase(
            record: record(ESMFixture.record("TREE", data: Data()))
        )
        #expect(base.modelPath == nil)
    }

    @Test func modelBaseRejectsUnsupportedRecordType() {
        let statBytes = ESMFixture.record("STAT", data: Data())
        #expect(throws: (any Error).self) {
            _ = try ModelBase(record: record(statBytes))
        }
    }

    @Test func decodesLocalizedNameAndActivatorOverride() throws {
        var name = Data()
        name.appendUInt32(0x1234)
        var override = Data()
        override.appendUInt32(0x5678)
        let fields = ESMFixture.field("FULL", name)
            + ESMFixture.field("RNAM", override)
        let base = try ModelBase(
            record: record(ESMFixture.record("ACTI", data: fields)),
            localized: true
        )
        #expect(base.name == .tableID(0x1234))
        #expect(base.activateTextOverride == .tableID(0x5678))
    }

    /// An empty name refuses the use, except on water and on a talking activator.
    @Test func anEmptyNameRefusesTheUse() throws {
        let name = ESMFixture.field("FULL", ESMFixture.zstring("Lever"))
        let empty = ESMFixture.field("FULL", ESMFixture.zstring(""))
        let water = ESMFixture.field("WNAM", Data([1, 0, 0, 0]))
        let refused = [("ACTI", Data()), ("ACTI", empty), ("DOOR", Data())]
        let passed = [("ACTI", name), ("ACTI", water), ("TACT", Data())]
        for (type, fields) in refused {
            #expect(try ModelBase(record: record(ESMFixture.record(type, data: fields)))
                .refusesUseWithoutName)
        }
        for (type, fields) in passed {
            #expect(try !ModelBase(record: record(ESMFixture.record(type, data: fields)))
                .refusesUseWithoutName)
        }
    }

    @Test func ignoresActivatorOverrideOnOtherRecordTypes() throws {
        let fields = ESMFixture.field("RNAM", ESMFixture.zstring("Mine"))
        let base = try ModelBase(
            record: record(ESMFixture.record("DOOR", data: fields))
        )
        #expect(base.activateTextOverride == nil)
    }

    /// A truncated FULL costs only the name; the record still decodes.
    @Test func talliesTruncatedLocalizedModelBaseText() throws {
        let fields = ESMFixture.field("FULL", Data([1, 2, 3]))
            + ESMFixture.field("EDID", ESMFixture.zstring("ShortName"))
        let base = try ModelBase(
            record: record(ESMFixture.record("ACTI", data: fields)),
            localized: true
        )
        #expect(base.name == nil)
        #expect(base.editorID == "ShortName")
        #expect(base.skipped.counts == [.malformedField("FULL"): 1])
    }

    @Test func theAutomaticFlagMarksADoor() throws {
        let door = try ModelBase(record: record(ESMFixture.record(
            "DOOR", data: ESMFixture.field("FNAM", Data([0x02]))
        )))
        let plain = try ModelBase(record: record(ESMFixture.record("DOOR", data: Data())))
        #expect(door.isAutomaticDoor)
        #expect(!plain.isAutomaticDoor)
    }

    /// `CommonBedDouble01L` (`000F5101`) has MNAM `0x88000001`: only marker 0 is on.
    @Test func furnitureFlagsPickTheMarkersInUse() throws {
        var flags = Data()
        flags.appendUInt32(0x8800_0001)
        let leftBed = try ModelBase(record: record(ESMFixture.record(
            "FURN", data: ESMFixture.field("MNAM", flags)
        )))
        let chair = try ModelBase(record: record(ESMFixture.record("FURN", data: Data())))

        #expect(leftBed.furnitureFlags == 0x8800_0001)
        #expect(leftBed.usesFurnitureMarker(0))
        #expect(!leftBed.usesFurnitureMarker(1))
        #expect(!leftBed.usesFurnitureMarker(24))
        #expect(chair.furnitureFlags == nil)
        #expect(chair.usesFurnitureMarker(5))
    }
}
