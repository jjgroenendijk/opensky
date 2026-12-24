// PKRN chunk: the running steps of a package and the flight come back, and a session without them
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
struct PackageProgressSaveTests {
    private let guardKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_B131)
    nonisolated private static let run = SavedPackageRun(
        package: FormID(0x130),
        steps: [
            SavedPackageStep(node: 3, stop: 2, walksBack: true),
            SavedPackageStep(node: 4, isWaiting: true, seconds: 2.5)
        ],
        branches: [SavedPackageBranch(node: 0, child: 1)], retries: [7]
    )

    @Test(arguments: [
        PackageProgressState(run: run), PackageProgressState(run: run, flies: true),
        PackageProgressState(run: nil, flies: false)
    ])
    func aPlaceInAPackageSurvivesAnEncodeAndDecode(state: PackageProgressState) throws {
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: guardKey, cell: .exterior(CellCoordinate(x: 5, y: -24)),
                    components: [state.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("PKRN".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[guardKey]?.component(PackageProgressState.self) == state)
    }

    /// An older save has no chunk and still loads.
    @Test func noPackageWritesNoChunk() throws {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("PKRN".utf8)) == nil)
        #expect(try OpenSkySaveDecoder.decode(data).snapshot[guardKey] == nil)
    }

    @Test func anUnknownFlightFailsTheLoad() {
        var payload = BinaryWriter()
        payload.writeUInt32(1)
        payload.writeKey(guardKey)
        payload.writeCell(nil)
        payload.writeUInt8(3)
        payload.writeUInt8(0)
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySavePackageProgress.decode(payload.data)
        }
        var flag = BinaryWriter()
        flag.writeUInt32(1)
        flag.writeKey(guardKey)
        flag.writeCell(nil)
        flag.writeUInt8(0)
        flag.writeUInt8(2)
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySavePackageProgress.decode(flag.data)
        }
    }
}
