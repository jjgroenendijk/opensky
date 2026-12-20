// A fixed-dimensions world keeps a travelling player within half the loaded grid of its
// WCTR cell (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct WorldspaceFixedAreaTests {
    private let centre = SIMD2<Int16>(3, -2)

    @Test func aPositionInsideTheAreaStays() {
        // Cell (5, -4) is 2 cells from (3, -2) on each axis: still inside a grid of 5.
        let inside = SIMD3<Float>(5 * 4096 + 10, -4 * 4096 + 10, 70)
        #expect(Worldspace.clamped(inside, centre: centre) == inside)
    }

    @Test func aPositionOutsideMovesToTheCentreCornerAndKeepsItsHeight() {
        let outside = SIMD3<Float>(6 * 4096 + 10, -2 * 4096, 70)
        let moved = Worldspace.clamped(outside, centre: centre)
        #expect(all(moved .== SIMD3<Float>(3 * 4096, -2 * 4096, 70)))
    }

    @Test func aWorldWithoutFixedDimensionsKeepsEveryPosition() {
        let far = SIMD3<Float>(100 * 4096, 0, 0)
        #expect(Worldspace.clamped(far, centre: nil) == far)
    }

    /// Flag 0x40 with `WCTR` (3, -2) clamps; without the flag the same `WCTR` does not.
    @Test func onlyTheFixedDimensionsFlagTurnsTheAreaOn() throws {
        let outside = SIMD3<Float>(20 * 4096, 0, 5)
        let fixed = try Self.world(data: 0x40)
        #expect(fixed.fixedAreaCentre == centre)
        #expect(all(fixed.clampedToFixedArea(outside) .== SIMD3<Float>(3 * 4096, -2 * 4096, 5)))
        let open = try Self.world(data: 0)
        #expect(open.fixedAreaCentre == nil)
        #expect(all(open.clampedToFixedArea(outside) .== outside))
    }

    private static func world(data: UInt8) throws -> Worldspace {
        var wctr = Data()
        wctr.appendUInt16(UInt16(bitPattern: 3))
        wctr.appendUInt16(UInt16(bitPattern: -2))
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("SmallWorld"))
            + ESMFixture.field("DATA", Data([data])) + ESMFixture.field("WCTR", wctr)
        let bytes = ESMFixture.record("WRLD", formID: 0x800, data: fields)
        let children = try ESMGroup.parseChildren(in: bytes, range: 0 ..< bytes.count)
        guard case let .record(record)? = children.first else {
            throw ESMError.malformed("fixture did not produce a record")
        }
        return try Worldspace(record: record, localized: false)
    }
}
