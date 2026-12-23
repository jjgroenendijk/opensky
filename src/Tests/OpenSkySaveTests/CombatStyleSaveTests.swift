// CMST chunk: a style set on a placed actor comes back, and a session with none writes no
// chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CombatStyleSaveTests {
    private let bandit = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_2345)

    @Test func aStyleSurvivesAnEncodeAndDecode() throws {
        let style = ReferenceCombatStyle(
            style: .plugin(name: "skyrim.esm", objectID: 0x0003_BE1B)
        )
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: bandit, cell: .interior(FormID(0x0000_1D00)),
                    components: [style.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("CMST".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[bandit]?.component(ReferenceCombatStyle.self) == style)
    }

    @Test func noStyleWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("CMST".utf8)) == nil)
    }
}
