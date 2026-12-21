// The `MHDT` of a worldspace comes from the last plugin that has it.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct LoadOrderPluginsWorldspacesTests {
    /// Cell (0, 0) only, all four quarters at `height`.
    private static func plugin(
        name: String, height: UInt8?, masters: [String]
    ) throws -> ESMFile {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring(name))
        if let height {
            fields += ESMFixture.field(
                "MHDT", Data(count: 8) + Data([height, height, height, height])
            )
        }
        let world = ESMFixture.record("WRLD", formID: 0x3C, data: fields)
        return try ESMFile(
            data: ESMFixture.tes4(masters: masters) + ESMFixture.topGroup("WRLD", contents: world)
        )
    }

    private static func world(_ heights: [UInt8?]) throws -> Worldspace? {
        let plugins = try heights.enumerated().map { index, height in
            try (
                name: index == 0 ? "Skyrim.esm" : "Mod\(index).esp",
                file: plugin(
                    name: "World\(index)", height: height,
                    masters: index == 0 ? [] : ["Skyrim.esm"]
                )
            )
        }
        var skipped = SkippedRecords()
        return LoadOrderPlugins(plugins).worldspaces(skipped: &skipped)[0x3C]
    }

    @Test(arguments: [
        ([80, nil], 80), ([80, 90, nil], 90), ([80, 90], 90), ([nil, 70], 70)
    ] as [([UInt8?], Int)])
    func anOverrideWithoutHeightsKeepsTheEarlierOnes(heights: [UInt8?], byte: Int) throws {
        let world = try #require(try Self.world(heights))
        #expect(world.editorID == "World\(heights.count - 1)")
        #expect(world.details.maxHeights?.height(at: .zero) == Float(byte * 256 - 16384))
    }

    @Test func noPluginWithHeightsGivesNone() throws {
        #expect(try #require(try Self.world([nil, nil])).details.maxHeights == nil)
    }
}
