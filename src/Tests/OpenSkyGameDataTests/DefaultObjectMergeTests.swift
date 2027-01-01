// A later plugin's copy of the default object record adds to the earlier ones, by tag.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct DefaultObjectMergeTests {
    private static func plugin(_ tags: [(String, UInt32)]) throws -> ESMFile {
        var entries = Data()
        for (tag, object) in tags {
            entries += Data(tag.utf8)
            entries.appendUInt32(object)
        }
        return try ESMFixture.plugin(records: [
            ESMFixture.record("DOBJ", formID: 0x31, data: ESMFixture.field("DNAM", entries))
        ])
    }

    private static func loadOrder() throws -> LoadOrderPlugins {
        try LoadOrderPlugins([
            ("Base.esm", plugin([
                ("PVMA", 0x10), ("PVFA", 0x11), ("BAPO", 0x12), ("BAPS", 0x13),
                ("PUSG", 0x14), ("NASD", 0x15), ("HVFS", 0x16)
            ])),
            ("Patch.esm", plugin([("SRVT", 0x20), ("PVFA", 0x21), ("NASD", 0)]))
        ])
    }

    @Test func aTagOfAnEarlierPluginStays() throws {
        let voices = try PlayerVoiceDefaults(loadOrder: Self.loadOrder())
        #expect(voices == PlayerVoiceDefaults(male: FormID(0x10), female: FormID(0x0100_0021)))
        let brews = try BrewTemplates(loadOrder: Self.loadOrder())
        #expect(brews == BrewTemplates(potion: FormID(0x12), poison: FormID(0x13)))
        let sounds = try ItemSoundDefaults(loadOrder: Self.loadOrder())
        #expect(sounds.sound(for: .miscellaneous, .pickUp) == FormID(0x14))
        #expect(sounds.harvestFailed == FormID(0x16))
        #expect(sounds.noActivation == nil, "a null entry clears the tag")
    }
}
