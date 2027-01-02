// CRIS chunk: the get-up of a raised corpse comes back, and a session without one writes no chunk.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CorpseRiseSaveTests {
    nonisolated private static let bandit = ReferenceKey.plugin(
        name: "skyrim.esm", objectID: 0x101
    )

    @Test func aRiseSurvivesAnEncodeAndDecode() throws {
        let rise = SavedCorpseRise(elapsed: 2)
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: Self.bandit, cell: nil, components: [rise.erased])],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot[Self.bandit]?.component(SavedCorpseRise.self) == rise)
    }

    @Test func noRiseWritesNoChunk() {
        let snapshot = OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        #expect(OpenSkySaveFixture.encode(snapshot).range(of: Data("CRIS".utf8)) == nil)
    }
}
