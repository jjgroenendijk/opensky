// DYNG chunk: the dying timers come back, and a session without one writes no chunk.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct DyingTimeSaveTests {
    nonisolated private static let bandit = ReferenceKey.plugin(
        name: "skyrim.esm", objectID: 0x101
    )
    private static let tag = Data("DYNG".utf8)

    @Test(arguments: [
        SavedDyingTime(secondsLeft: 1.25, killer: .player),
        SavedDyingTime(secondsLeft: 0.5, killer: nil)
    ])
    func aTimerSurvivesAnEncodeAndDecode(time: SavedDyingTime) throws {
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: Self.bandit, cell: nil, components: [time.erased])],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot[Self.bandit]?.component(SavedDyingTime.self) == time)
    }

    @Test func nobodyDyingWritesNoChunk() {
        let snapshot = OpenSkySaveFixture.snapshot(
            [], bystanderCell: OpenSkySaveFixture.riverwood
        )
        #expect(OpenSkySaveFixture.encode(snapshot).range(of: Self.tag) == nil)
    }
}
