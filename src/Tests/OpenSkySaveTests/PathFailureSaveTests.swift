// PTHF chunk: the count of failed paths and the waiting move come back, and a session without one
// writes no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PathFailureSaveTests {
    private let guardKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_B131)

    @Test(arguments: [
        nil, SceneSpace.interior(FormID(0x200)), SceneSpace.worldspace("tamriel")
    ])
    func aCountSurvivesAnEncodeAndDecode(space: SceneSpace?) throws {
        let move = PathFallbackMove(point: SIMD3(4, 5, -6), radius: 20.5, seconds: 3.25)
        let failures = PathFailureState(
            count: 2, place: SIMD3(1, -2, 3.5), space: space, move: space == nil ? nil : move
        )
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: guardKey, cell: .exterior(CellCoordinate(x: 5, y: -24)),
                    components: [failures.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("PTHF".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[guardKey]?.component(PathFailureState.self) == failures)
    }

    @Test func noFailureWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("PTHF".utf8)) == nil)
    }
}
