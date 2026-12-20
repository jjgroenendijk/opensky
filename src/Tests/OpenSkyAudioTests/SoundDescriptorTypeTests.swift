// The SNDR descriptor type and the sound names, over synthetic ESM fields only.
// See docs/skyrim/formats/sound.md.

import Foundation
@testable import OpenSkyAudio
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import Testing

struct SoundDescriptorTypeTests {
    private let records = SoundRecordTests()

    /// Only the standard type builds a descriptor (docs/skyrim/formats/sound.md#sndr).
    @Test func anUnknownOrMissingTypeBuildsNoDescriptor() throws {
        let track = ESMFixture.field("ANAM", ESMFixture.zstring("fx\\a.wav"))
        for fields in [
            track,
            ESMFixture.field("CNAM", records.uint32(3)) + track,
            ESMFixture.field("CNAM", Data(count: 3)) + track
        ] {
            #expect(throws: ESMError.self) {
                _ = try SoundDescriptor(record: ESMFixture.parseRecord(
                    ESMFixture.record("SNDR", data: fields)
                ))
            }
        }
        let store = try records.soundStore(
            descriptors: ESMFixture.record("SNDR", formID: 0x200, data: track),
            sounds: ESMFixture.record("SOUN", formID: 0x300, data: ESMFixture.field(
                "SDSC", records.uint32(0x200)
            ))
        )
        #expect(store.descriptor(FormID(0x200)) == nil)
        #expect(store.skippedRecords.count(of: "SNDR") == 1)
        #expect(throws: SoundResolveError.descriptorNotFound(FormID(0x200), sound: FormID(0x300))) {
            _ = try store.resolve(sound: FormID(0x300))
        }
    }

    @Test func fieldsBeforeTheTypeAreIgnored() throws {
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("Early"))
            + ESMFixture.field("GNAM", records.uint32(0x100))
            + ESMFixture.field("ANAM", ESMFixture.zstring("fx\\early.wav"))
            + ESMFixture.soundDescriptorType
            + ESMFixture.field("ANAM", ESMFixture.zstring("fx\\late.wav"))
        let descriptor = try SoundDescriptor(record: ESMFixture.parseRecord(
            ESMFixture.record("SNDR", data: fields)
        ))
        #expect(descriptor.editorID == "Early")
        #expect(descriptor.category == nil)
        #expect(descriptor.tracks == ["fx\\late.wav"])
    }

    /// Sounds play by `SNDR` or `SOUN` editor ID (docs/skyrim/formats/sound.md#soun).
    @Test func aSoundNamePlaysADescriptorOrAMarkersDescriptor() throws {
        let descriptor = ESMFixture.field("EDID", ESMFixture.zstring("UIMenuOK"))
            + ESMFixture.soundDescriptorType
            + ESMFixture.field("ANAM", ESMFixture.zstring("fx\\ok.wav"))
        let marker = ESMFixture.field("EDID", ESMFixture.zstring("NPCHumanDrowning"))
            + ESMFixture.field("SDSC", records.uint32(0x200))
        let store = try records.soundStore(
            descriptors: ESMFixture.record("SNDR", formID: 0x200, data: descriptor),
            sounds: ESMFixture.record("SOUN", formID: 0x300, data: marker)
        )
        #expect(store.resolve(named: "uimenuok")?.descriptor.formID == FormID(0x200))
        let drowning = try #require(store.resolve(named: "NPCHumanDrowning"))
        #expect(drowning.sound.formID == FormID(0x300))
        #expect(drowning.descriptor.formID == FormID(0x200))
        #expect(store.resolve(named: "Missing") == nil)
    }
}
