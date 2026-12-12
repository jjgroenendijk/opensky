// Where a load door puts an NPC, and whether that cell is loaded. Synthetic records only.

import Foundation
@testable import OpenSkyAIAdapters
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct NPCDoorArrivalTests {
    private static let house = FormID(0x900)

    private static func door() throws -> PlacedReference {
        var xtel = Data()
        xtel.appendUInt32(0x950)
        for value: Float in [2061, 2612, 176, 0.3, 0.2, 1.5] {
            xtel.appendFloat32(value)
        }
        xtel.appendUInt32(0)
        var data = Data()
        for _ in 0 ..< 6 {
            data.appendFloat32(0)
        }
        let fields = ESMFixture.field("NAME", Data([0x12, 0x08, 0, 0]))
            + ESMFixture.field("DATA", data) + ESMFixture.field("XTEL", xtel)
        return try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x940, data: fields)
        ))
    }

    @Test func anInteriorDoorPutsTheActorOnItsMarkerWithItsHeading() throws {
        let arrival = try #require(NPCDoorArrival.of(
            Self.door(), interiorCell: { $0 == FormID(0x950) ? Self.house : nil },
            worldspace: { _ in nil }
        ))
        #expect(arrival.location == .interior(Self.house))
        #expect(arrival.worldspace == nil)
        #expect(arrival.placement.position == SIMD3(2061, 2612, 176))
        #expect(arrival.placement.rotation == SIMD3(0, 0, 1.5))
        #expect(!arrival.isLoaded(resident: [], worldspace: nil))
        #expect(arrival.isLoaded(resident: [.interior(Self.house)], worldspace: "Tamriel"))
    }

    @Test func anExteriorDoorNeedsTheResidentWorldspace() throws {
        let arrival = try #require(NPCDoorArrival.of(
            Self.door(), interiorCell: { _ in nil }, worldspace: { _ in "RiftenWorld" }
        ))
        let square = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
        #expect(arrival.location == square)
        #expect(arrival.isLoaded(resident: [square], worldspace: "riftenworld"))
        #expect(!arrival.isLoaded(resident: [square], worldspace: "Tamriel"))
    }
}
