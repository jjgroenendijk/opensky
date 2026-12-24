// The point of an "in cell" package location: markers first, then a door arrival, a static,
// and the last reference. Synthetic records only.

import Foundation
import OpenSkyAIPackages
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct InCellPointTests {
    private static let house = FormID(0x900)
    private static let street = FormID(0x901)
    private static let chair: UInt32 = 0x810
    private static let wall: UInt32 = 0x811
    private static let doorBase: UInt32 = 0x812

    private static var records: InCellPoint.Records {
        InCellPoint.Records(
            location: { $0 == house ? .interior(house) : .exterior(CellCoordinate(x: 1, y: 0)) },
            cell: { $0.rawValue < 0x1000 ? nil : $0.rawValue < 0x2000 ? house : street },
            world: { $0 == street || $0.rawValue >= 0x2000 ? FormID(0x3C) : nil },
            arrival: { _ in PlacedReference.Placement(position: SIMD3(7, 7, 7), rotation: .zero) },
            baseType: { $0.rawValue == wall ? "STAT" : $0.rawValue == doorBase ? "DOOR" : "FURN" },
            ground: { cell, point in cell == street ? (point.x > 5000 ? 60 : -5) : 1000 }
        )
    }

    private static func placement(
        _ id: UInt32, base: UInt32, at position: SIMD3<Float>, door: Bool = false
    ) throws -> PersistentPlacement {
        var data = Data()
        for value in [position.x, position.y, position.z, 0, 0, 0] {
            data.appendFloat32(value)
        }
        var fields = ESMFixture.field("NAME", PackageRuntimeFixture.formIDData(base))
            + ESMFixture.field("DATA", data)
        if door {
            var xtel = Data()
            xtel.appendUInt32(0x2FFF)
            for _ in 0 ..< 6 {
                xtel.appendFloat32(0)
            }
            xtel.appendUInt32(0)
            fields += ESMFixture.field("XTEL", xtel)
        }
        let reference = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: id, data: fields)
        ))
        return PersistentPlacement(
            key: PackageRuntimeFixture.key(id), formID: FormID(id), record: .reference(reference),
            actorBase: nil
        )
    }

    private static func point(
        _ placements: [PersistentPlacement],
        in cell: FormID = house
    ) -> SIMD3<Float>? {
        InCellPoint.point(of: cell, placements: placements, records: records)
    }

    @Test func theFirstMarkerOfTheBestKindWins() throws {
        let chair = try Self.placement(0x1001, base: Self.chair, at: SIMD3(1, 0, 0))
        let xMarker = try Self.placement(0x1002, base: 0x3B, at: SIMD3(2, 0, 0))
        let heading = try Self.placement(0x1003, base: 0x34, at: SIMD3(3, 0, 0))
        let secondHeading = try Self.placement(0x1004, base: 0x34, at: SIMD3(4, 0, 0))
        let coc = try Self.placement(0x1005, base: 0x32, at: SIMD3(5, 0, 0))
        #expect(Self.point([chair, xMarker, heading, secondHeading]) == SIMD3(3, 0, 0))
        #expect(Self.point([chair, xMarker, heading, coc]) == SIMD3(5, 0, 0))
        #expect(Self.point([chair, xMarker]) == SIMD3(2, 0, 0))
    }

    @Test func aDoorArrivalComesBeforeAStaticAndAStaticBeforeTheLastReference() throws {
        let chair = try Self.placement(0x1001, base: Self.chair, at: SIMD3(1, 0, 0))
        let wall = try Self.placement(0x1002, base: Self.wall, at: SIMD3(2, 0, 0))
        let door = try Self.placement(0x1003, base: Self.doorBase, at: SIMD3(3, 0, 0), door: true)
        let lastChair = try Self.placement(0x1004, base: Self.chair, at: SIMD3(4, 0, 0))
        #expect(Self.point([chair, wall, door]) == SIMD3(7, 7, 7))
        #expect(Self.point([chair, wall, lastChair]) == SIMD3(2, 0, 0))
        #expect(Self.point([chair, lastChair]) == SIMD3(4, 0, 0))
        #expect(Self.point([]) == nil)
    }

    @Test func anExteriorCandidateMustLieInTheGridSquare() throws {
        let outside = try Self.placement(0x2001, base: 0x3B, at: SIMD3(100, 100, 0))
        let inside = try Self.placement(0x2002, base: 0x3B, at: SIMD3(4200, 100, 0))
        let interior = try Self.placement(0x1001, base: 0x3B, at: SIMD3(4300, 100, 0))
        #expect(Self.point([outside, interior, inside], in: Self.street) == SIMD3(4200, 100, 0))
    }

    /// The whole load order's references are read, so only the likely ones are looked up.
    @Test func aReferenceOfAnotherCellCostsNoRecordLookup() throws {
        var elsewhere = try Self.placement(0x1001, base: 0x32, at: SIMD3(1, 0, 0))
        elsewhere.cell = FormID(0x777)
        var here = try Self.placement(0x1002, base: 0x3B, at: SIMD3(2, 0, 0))
        here.cell = Self.house
        var asked: [UInt32] = []
        var records = Self.records
        records.cell = { formID in
            asked.append(formID.rawValue)
            return Self.house
        }
        let point = InCellPoint.point(
            of: Self.house, placements: [elsewhere, here], records: records
        )
        #expect(point == SIMD3(2, 0, 0))
        #expect(asked == [0x1002])
    }

    /// Only an exterior point below the ground is raised; an interior one stays.
    @Test func anExteriorPointBelowTheGroundIsRaisedToIt() throws {
        let sunken = try Self.placement(0x2001, base: 0x3B, at: SIMD3(6000, 100, 20))
        #expect(Self.point([sunken], in: Self.street) == SIMD3(6000, 100, 60))
        let indoors = try Self.placement(0x1001, base: 0x3B, at: SIMD3(6000, 100, 20))
        #expect(Self.point([indoors]) == SIMD3(6000, 100, 20))
    }
}
