// The GDCR chunk. A load turns the order of the list round.

import Foundation
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

struct GuardCrimesSaveTests {
    private static let guardKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x10000)

    private static func reload(_ crimes: [CrimeKind]) throws -> [CrimeKind] {
        let snapshot = OpenSkySaveFixture.snapshot([OpenSkySaveFixture.entry(
            key: guardKey, cell: nil, components: [GuardCrimeList(crimes: crimes).erased]
        )], bystanderCell: nil)
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(snapshot))
        return file.snapshot.entries.first { $0.key == guardKey }?.delta
            .component(GuardCrimeList.self)?.crimes ?? []
    }

    @Test func aLoadTurnsTheListRound() throws {
        let once = try Self.reload([.murder, .assault, .theft])
        #expect(once == [.theft, .assault, .murder])
        #expect(try Self.reload(once) == [.murder, .assault, .theft])
    }
}
