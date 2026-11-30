// The worldspace's coarse maximum heights: cell, quarter, and height per point.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct WorldMaxHeightsTests {
    /// Tamriel's bounds, with the four quarters of cell (-8, -19) set and zero elsewhere.
    private static func tamriel() throws -> WorldMaxHeights {
        let bounds: [Int16] = [-57, -43, 62, 51]
        var data = Data()
        for value in bounds {
            let bits = UInt16(bitPattern: value)
            data.append(contentsOf: [UInt8(bits & 0xFF), UInt8(bits >> 8)])
        }
        var quarters = Data(count: 120 * 95 * 4)
        quarters.replaceSubrange(4 * 4679 ..< 4 * 4679 + 4, with: [71, 78, 73, 86])
        return try WorldMaxHeights(data: data + quarters)
    }

    @Test func aNegativePointFlipsItsQuarters() throws {
        let heights = try Self.tamriel()
        #expect(heights.minCell == SIMD2(-57, -43))
        #expect(heights.height(at: SIMD2(-30000, -76000)) == Float(78 * 256 - 16384))
        #expect(heights.height(at: SIMD2(-32000, -76000)) == Float(71 * 256 - 16384))
        #expect(heights.height(at: SIMD2(-30000, -74000)) == Float(86 * 256 - 16384))
        #expect(heights.height(at: SIMD2(1000, 1000)) == -16384)
        #expect(heights.height(at: SIMD2(-300_000, 0)) == nil)
    }

    @Test func theQuarterCountsFromZeroByMagnitude() {
        #expect(WorldMaxHeights.quarter(100) == 0)
        #expect(WorldMaxHeights.quarter(3000) == 1)
        #expect(WorldMaxHeights.quarter(-2048) == 0)
        #expect(WorldMaxHeights.quarter(-4096) == 1)
        #expect(WorldMaxHeights.quarter(-1000) == 1)
    }

    @Test func aShortGridAnswersNothing() throws {
        let heights = try WorldMaxHeights(data: ESMFixture.u8(0, 0, 0, 0, 1, 0, 1, 0))
        #expect(heights.height(at: SIMD2(10, 10)) == nil)
    }
}
