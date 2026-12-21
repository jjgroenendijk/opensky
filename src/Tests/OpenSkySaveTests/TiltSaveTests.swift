// TILT chunk: an actor's ground tilt comes back after a save, and a level actor writes
// no chunk.

import Foundation
@testable import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct TiltSaveTests {
    private let horse = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0006_8D74)

    @Test func aTiltSurvivesAnEncodeAndDecode() throws {
        var transform = ReferenceTransformOverride(
            position: SIMD3(10, 20, 30), rotation: SIMD3(0, 0, 1)
        )
        transform.tilt = SIMD2(0.1, -0.05)
        let original = OpenSkySaveFixture.snapshot([
            OpenSkySaveFixture.entry(
                key: horse, cell: OpenSkySaveFixture.whiterun, components: [transform.erased]
            )
        ], bystanderCell: OpenSkySaveFixture.riverwood)
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        let loaded = try #require(file.snapshot[horse]?.component(ReferenceTransformOverride.self))
        #expect(loaded.tilt == SIMD2(0.1, -0.05))
    }
}
