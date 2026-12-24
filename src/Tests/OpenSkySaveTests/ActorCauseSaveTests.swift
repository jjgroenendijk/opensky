// ACAU chunk: the actor to blame for what a reference does comes back, and a session with
// none writes no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ActorCauseSaveTests {
    private let trap = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_2345)

    @Test func aCauseSurvivesAnEncodeAndDecode() throws {
        let cause = ReferenceActorCause(actor: .player, position: SIMD3(1, 2, 3))
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: trap, cell: .interior(FormID(0x0000_1D00)),
                    components: [cause.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("ACAU".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[trap]?.component(ReferenceActorCause.self) == cause)
    }

    @Test func noCauseWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("ACAU".utf8)) == nil)
    }
}
