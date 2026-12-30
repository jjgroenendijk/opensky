// RIDE chunk: each ride comes back, and a session without one writes no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkySave
import OpenSkySaveFixtures
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct RideSaveTests {
    nonisolated private static let horse = ReferenceKey.plugin(
        name: "skyrim.esm", objectID: 0x0006_54E1
    )
    nonisolated private static let old = ReferenceKey.generated(4)
    private static let tag = Data("RIDE".utf8)

    @Test(arguments: [
        SavedRide(carrier: horse), SavedRide(carrier: horse, seat: .vehicle),
        SavedRide(carrier: nil, lastMount: old),
        SavedRide(
            carrier: horse, lastMount: old,
            dragon: SavedRide.Dragon(
                flies: true, waitingOrder: .flight, isFlightMarked: true, landTimer: 1.5,
                orbitMarker: SIMD3(1, 2, 3)
            )
        ),
        SavedRide(carrier: horse, dragon: SavedRide.Dragon(flies: false))
    ])
    func aRideSurvivesAnEncodeAndDecode(ride: SavedRide) throws {
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: .player, cell: nil, components: [ride.erased])],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Self.tag) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot[.player]?.component(SavedRide.self) == ride)
    }

    @Test func nobodyRidingWritesNoChunk() {
        let snapshot = OpenSkySaveFixture.snapshot(
            [], bystanderCell: OpenSkySaveFixture.riverwood
        )
        #expect(OpenSkySaveFixture.encode(snapshot).range(of: Self.tag) == nil)
    }
}
