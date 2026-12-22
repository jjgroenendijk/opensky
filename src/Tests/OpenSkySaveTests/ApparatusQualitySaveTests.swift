// APQL chunk: the qualities a script set come back, and a session without one writes
// no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventoryInterface
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ApparatusQualitySaveTests {
    private let playerKey = ReferenceKey.player

    @Test func qualitiesSurviveAnEncodeAndDecode() throws {
        let qualities = ApparatusQualityState(values: [0x0001_3989: 3, 0x0001_2EB7: -1])
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: playerKey, cell: .interior(FormID(0x0000_1D00)),
                    components: [qualities.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("APQL".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[playerKey]?.component(ApparatusQualityState.self) == qualities)
    }

    @Test func noChangedQualityWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("APQL".utf8)) == nil)
    }
}
