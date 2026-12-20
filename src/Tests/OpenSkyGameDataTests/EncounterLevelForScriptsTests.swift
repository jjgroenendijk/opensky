// `CalculateEncounterLevel`: the encounter level of a place times the difficulty's
// multiplier (docs/skyrim/items/leveled-lists.md#encounter-level-for-scripts).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import Testing

@Suite("Encounter level for scripts")
struct EncounterLevelForScriptsTests {
    private let reference = ReferenceKey.plugin(name: "test.esm", objectID: 0x0500)

    private func level(player: Int, difficulty: Int32) -> Int32 {
        LeveledListRoller(playerLevel: PlayerLevelSource(player))
            .encounterLevel(of: reference, cell: nil, difficulty: difficulty)
    }

    @Test func theDifficultyScalesThePlayerLevelOutsideAZone() {
        #expect(level(player: 20, difficulty: 0) == 6)
        #expect(level(player: 20, difficulty: 1) == 13)
        #expect(level(player: 20, difficulty: 2) == 20)
        #expect(level(player: 20, difficulty: 3) == 25)
    }

    @Test func anUnknownDifficultyDoesNotScale() {
        #expect(level(player: 20, difficulty: 4) == 20)
        #expect(level(player: 20, difficulty: -1) == 20)
    }

    @Test func theAnswerIsAtLeastOne() {
        #expect(level(player: 1, difficulty: 0) == 1)
    }
}
