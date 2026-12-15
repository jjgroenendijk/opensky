// EQLK chunk: the items a script locked on come back, and a session with no lock writes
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
struct RemovalLockSaveTests {
    private let guardKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_2345)

    @Test func locksSurviveAnEncodeAndDecode() throws {
        let locks = ReferenceRemovalLocks(items: [FormID(0x0001_3989), FormID(0x0001_2EB7)])
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: guardKey, cell: .interior(FormID(0x0000_1D00)),
                    components: [locks.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("EQLK".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[guardKey]?.component(ReferenceRemovalLocks.self) == locks)
    }

    @Test func noLockWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("EQLK".utf8)) == nil)
    }
}
