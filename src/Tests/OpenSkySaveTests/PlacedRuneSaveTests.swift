// RUNS chunk: every field of a waiting rune survives a save, and no rune writes no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PlacedRuneSaveTests {
    private let mage = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_2345)
    private let fireRune = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0005_DB90)

    private func snapshot(_ runes: [SavedRune]) -> WorldStateSnapshot {
        OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(
                key: .player, cell: nil, components: [PlacedRunesState(runes: runes).erased]
            )],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
    }

    @Test func everyPartOfARuneSurvives() throws {
        var own = SavedRune(spell: fireRune, caster: .player)
        own.hand = .left
        own.flags = [.dualCast, .ignoresPlayer]
        own.strengths = [.init(magnitude: 110, area: 5, duration: 1)]
        own.position = SIMD3(10, -20, 30)
        own.cell = .interior(FormID(0x0000_1D00))
        own.age = 12.5
        var theirs = SavedRune(spell: fireRune, caster: mage)
        theirs.countdown = .init(trigger: .player, remaining: 0.1)
        let file = try OpenSkySaveDecoder.decode(
            OpenSkySaveFixture.encode(snapshot([own, theirs]))
        )
        let read = file.snapshot[.player]?.component(PlacedRunesState.self)
        #expect(read?.runes == [own, theirs])
    }

    @Test func noRuneWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(snapshot([]))
        #expect(data.range(of: Data("RUNS".utf8)) == nil)
    }
}
