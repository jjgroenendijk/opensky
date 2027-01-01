// The files that `Game.PrecacheCharGen` reads for the head parts of a race and a sex
// (docs/skyrim/scripting/papyrus-spell-natives.md#precachechargen).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct ChargenRecordsTests {
    private static let race = FormID(0x30)

    private static func part(
        _ id: UInt32, flags: UInt8, name: String, extra: UInt32? = nil
    ) -> Data {
        var data = ESMFixture.field("EDID", ESMFixture.zstring(name))
        data += ESMFixture.field("MODL", ESMFixture.zstring(name + ".nif"))
        data += ESMFixture.field("DATA", Data([flags]))
        if let extra {
            data += ESMFixture.field("HNAM", ESMFixture.words([extra]))
        }
        data += ESMFixture.field("NAM0", ESMFixture.words([2]))
        data += ESMFixture.field("NAM1", ESMFixture.zstring(name + ".tri"))
        data += ESMFixture.field("RNAM", ESMFixture.words([0x20]))
        return ESMFixture.record("HDPT", formID: id, data: data)
    }

    private static func records() throws -> ChargenRecords {
        let parts = part(0x10, flags: 0x03, name: "brow", extra: 0x11)
            + part(0x11, flags: 0x0A, name: "lash", extra: 0x10)
            + part(0x12, flags: 0x05, name: "braid")
        let list = ESMFixture.record(
            "FLST", formID: 0x20, data: ESMFixture.field("LNAM", ESMFixture.words([race.rawValue]))
        )
        let file = try ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("HDPT", contents: parts)
                + ESMFixture.topGroup("FLST", contents: list)
        )
        var skipped = SkippedRecords()
        return ChargenRecords(loadOrder: LoadOrderPlugins([("Test.esm", file)]), skipped: &skipped)
    }

    /// The two parts name each other, and each is read once.
    @Test func theFilesOfTheListedPartsAndTheirExtraParts() throws {
        let records = try Self.records()
        #expect(records.meshPaths(race: Self.race, isFemale: false)
            == ["brow.nif", "brow.tri", "lash.nif", "lash.tri"])
        #expect(records.meshPaths(race: Self.race, isFemale: true) == ["braid.nif", "braid.tri"])
        #expect(records.meshPaths(race: FormID(0x31), isFemale: false).isEmpty)
    }
}
