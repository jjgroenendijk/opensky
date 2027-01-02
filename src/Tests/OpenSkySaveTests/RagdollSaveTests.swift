// RGDL chunk: the bodies of a corpse come back, and a session without one writes no chunk.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct RagdollSaveTests {
    private static let bandit = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)

    @Test func theBodiesSurviveAnEncodeAndDecode() throws {
        let ragdoll = SavedRagdoll(bodies: [
            .init(position: SIMD3(1, 2, 3), rotation: SIMD4(0, 0, 0, 1), speeds: nil),
            .init(
                position: SIMD3(-4, 5, 6), rotation: SIMD4(1, 0, 0, 0),
                speeds: .init(linear: SIMD3(7, 8, 9), angular: SIMD3(0, 0.5, 0))
            )
        ])
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: Self.bandit, cell: nil, components: [ragdoll.erased])],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot[Self.bandit]?.component(SavedRagdoll.self) == ragdoll)
    }

    @Test func theBodiesOfAnObjectSurviveAnEncodeAndDecode() throws {
        let object = SavedObjectBodies(bodies: [
            SavedBody(position: SIMD3(1, 2, 3), rotation: SIMD4(0, 1, 0, 0), speeds: nil)
        ])
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: Self.bandit, cell: nil, components: [object.erased])],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot[Self.bandit]?.component(SavedObjectBodies.self) == object)
    }

    @Test func noCorpseWritesNoChunk() {
        let snapshot = OpenSkySaveFixture.snapshot(
            [], bystanderCell: OpenSkySaveFixture.riverwood
        )
        #expect(OpenSkySaveFixture.encode(snapshot).range(of: Data("RGDL".utf8)) == nil)
    }
}
