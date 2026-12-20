// Sound fields on ModelBase (DOOR, ACTI, CONT) from synthetic ESM fields.
// Layout: docs/skyrim/formats/world-records.md.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

extension RecordDecoderTests {
    @Test func decodesDoorSoundFields() throws {
        let fields = ESMFixture.field("SNAM", formID(0x100))
            + ESMFixture.field("ANAM", formID(0x101))
            + ESMFixture.field("BNAM", formID(0x102))
        let base = try ModelBase(record: record(ESMFixture.record(
            "DOOR", formID: 0x10, data: fields
        )))
        let sounds = try #require(base.sounds)
        #expect(sounds.activation == FormID(0x100))
        #expect(sounds.close == FormID(0x101))
        #expect(sounds.loop == FormID(0x102))
    }

    @Test func decodesActivatorSoundFields() throws {
        let fields = ESMFixture.field("SNAM", formID(0x200))
            + ESMFixture.field("VNAM", formID(0x201))
        let base = try ModelBase(record: record(ESMFixture.record(
            "ACTI", formID: 0x20, data: fields
        )))
        let sounds = try #require(base.sounds)
        // ACTI.SNAM is the looping bed, ACTI.VNAM is the activation one-shot.
        #expect(sounds.loop == FormID(0x200))
        #expect(sounds.activation == FormID(0x201))
        #expect(sounds.close == nil)
    }

    @Test func decodesContainerSoundFields() throws {
        // CONT close is QNAM, not ANAM — the cross-record trap.
        let fields = ESMFixture.field("SNAM", formID(0x300))
            + ESMFixture.field("QNAM", formID(0x301))
        let base = try ModelBase(record: record(ESMFixture.record(
            "CONT", formID: 0x30, data: fields
        )))
        let sounds = try #require(base.sounds)
        #expect(sounds.activation == FormID(0x300))
        #expect(sounds.close == FormID(0x301))
        #expect(sounds.loop == nil)
    }

    @Test func aContainerKeepsItsDataFlags() throws {
        let fields = ESMFixture.field("DATA", Data([0x05, 0, 0, 0, 0]))
        let base = try ModelBase(record: record(ESMFixture.record(
            "CONT", formID: 0x31, data: fields
        )))
        #expect(base.containerFlags == 0x05)
        #expect(base.containerAllowsSoundsWithAnimation)
        let door = try ModelBase(record: record(ESMFixture.record(
            "DOOR", formID: 0x32, data: ESMFixture.field("DATA", Data([0x05]))
        )))
        #expect(door.containerFlags == nil)
        #expect(!door.containerAllowsSoundsWithAnimation)
    }

    @Test func ignoresDoorSoundFieldsOnOtherTypes() throws {
        // ANAM/BNAM on CONT are different (non-sound) authoring fields and
        // must not contribute to ModelBase.sounds.
        let fields = ESMFixture.field("ANAM", formID(0x400))
            + ESMFixture.field("BNAM", formID(0x401))
        let base = try ModelBase(record: record(ESMFixture.record(
            "CONT", formID: 0x40, data: fields
        )))
        #expect(base.sounds == nil)
    }

    @Test func soundsNilWhenAllFieldsAbsent() throws {
        let base = try ModelBase(record: record(ESMFixture.record(
            "DOOR", data: ESMFixture.field("EDID", ESMFixture.zstring("Quiet"))
        )))
        #expect(base.sounds == nil)
    }

    @Test func skipsMalformedSoundFields() throws {
        // Wrong-size sound fields are skipped rather than throwing — mod-quirk
        // defense (AGENTS.md: malformed input must not crash the engine).
        let fields = ESMFixture.field("SNAM", Data(count: 3))
            + ESMFixture.field("QNAM", Data(count: 5))
        let base = try ModelBase(record: record(ESMFixture.record(
            "CONT", formID: 0x50, data: fields
        )))
        #expect(base.sounds == nil)
    }

    @Test func ignoresNullFormIDsInSoundFields() throws {
        let fields = ESMFixture.field("SNAM", formID(0))
        let base = try ModelBase(record: record(ESMFixture.record(
            "DOOR", formID: 0x60, data: fields
        )))
        #expect(base.sounds == nil)
    }

    private func formID(_ value: UInt32) -> Data {
        var data = Data()
        data.appendUInt32(value)
        return data
    }
}
