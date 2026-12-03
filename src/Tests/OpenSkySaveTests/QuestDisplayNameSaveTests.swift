// QDNM chunk: a display name a quest alias gave a reference comes back, with and without a
// MESG, and a session with no name writes no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyQuestsInterface
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct QuestDisplayNameSaveTests {
    private let sword = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_5EED)
    private let ring = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_5EEE)

    @Test func aDisplayNameSurvivesAnEncodeAndDecode() throws {
        let named = QuestDisplayName(
            message: FormID(0x0001_2345),
            quest: FormID(0x0002_0000),
            run: 3
        )
        let plain = QuestDisplayName(message: nil, quest: FormID(0x0002_0000), run: 1)
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: sword, cell: .exterior(CellCoordinate(x: 5, y: -24)),
                    components: [named.erased]
                ),
                OpenSkySaveFixture.entry(key: ring, cell: nil, components: [plain.erased])
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("QDNM".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[sword]?.component(QuestDisplayName.self) == named)
        #expect(file.snapshot[ring]?.component(QuestDisplayName.self) == plain)
    }

    @Test func noDisplayNameWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("QDNM".utf8)) == nil)
    }
}
