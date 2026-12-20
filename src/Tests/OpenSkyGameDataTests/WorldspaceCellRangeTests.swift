// The cells a quest alias search walks: `floor(NAM0 / 4096)` up to, but not including,
// `floor(NAM9 / 4096)`, joined over every plugin
// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct WorldspaceCellRangeTests {
    /// Bounds (-5000, -100) to (8192, 4100) give cells x from -2 to 1 and y from -1 to 0.
    @Test func theRangeStopsBeforeTheMaximumCell() {
        let range = WorldspaceCellRange(boundsMin: [-5000, -100], boundsMax: [8192, 4100])
        #expect(range.minimum == [-2, -1])
        #expect(range.end == [2, 1])
        #expect(range.contains([-8192, -4096, 0]))
        #expect(range.contains([8191, 4095, 0]))
        #expect(!range.contains([8192, 0, 0]))
        #expect(!range.contains([0, 4096, 0]))
        #expect(!range.contains([-8193, 0, 0]))
    }

    private static func world(_ formID: UInt32, low: [Float], high: [Float]) -> Data {
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("TestWorld"))
            + ESMFixture.field("DATA", Data([0]))
            + ESMFixture.field("NAM0", ESMFixture.f32(low))
            + ESMFixture.field("NAM9", ESMFixture.f32(high))
        return ESMFixture.record("WRLD", formID: formID, data: fields)
    }

    @Test func theBoundsJoinOverEveryPlugin() throws {
        let base = try ESMFixture.plugin(records: [
            Self.world(0x3C, low: [-8192, -4096], high: [4096, 8192])
        ])
        let patch = try ESMFixture.plugin(masters: ["Base.esm"], records: [
            Self.world(0x3C, low: [-4096, -12288], high: [12288, 0])
        ])
        let index = RecordIndex(
            plugins: [("Base.esm", base), ("Patch.esm", patch)], recordTypes: ["WRLD"]
        )
        let ranges = WorldspaceCellRanges(index: index)
        let range = try #require(ranges.range(editorID: "testworld"))
        #expect(range.minimum == [-2, -3])
        #expect(range.end == [3, 2])
        let id = try #require(index.resolvedID(FormID(0x3C), fromPlugin: "Base.esm"))
        #expect(ranges.byWorldspace[id] == range)
    }
}
