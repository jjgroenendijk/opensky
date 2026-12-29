// LVRL chunk: a frozen leveled-roll level comes back, and a session that froze none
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
struct LeveledRollSaveTests {
    private let bandit = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_C0DE)

    @Test func aFrozenLevelSurvivesAnEncodeAndDecode() throws {
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: bandit,
                    cell: .exterior(CellCoordinate(x: 5, y: -24)),
                    components: [LeveledRollState(playerLevel: 12).erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("LVRL".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[bandit]?.component(LeveledRollState.self)?.playerLevel == 12)
    }

    /// The picks come back whole: an empty answer, the count, and the owner data.
    @Test func theKeptPicksSurviveAnEncodeAndDecode() throws {
        let plain = LeveledList.Entry(addedForm: FormID(0x20), level: 4, count: 2)
        let owned = plain.owned(by: FormID(0x30), ownerCondition: 1, condition: 0.5)
        let worn = plain.owned(by: nil, ownerCondition: 0, condition: 0.25)
        var picks = KeptLeveledPicks()
        picks.keep([], of: FormID(0x100), count: 1)
        picks.keep([
            LeveledPick(entry: plain, count: 2), LeveledPick(entry: owned, count: 4),
            LeveledPick(entry: worn, count: 1)
        ], of: FormID(0x100), count: 2)
        let state = LeveledRollState(playerLevel: 12, picks: picks)
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(
                key: bandit, cell: .exterior(CellCoordinate(x: 5, y: -24)),
                components: [state.erased]
            )],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot[bandit]?.component(LeveledRollState.self) == state)
        #expect(file.snapshot == original)
    }

    @Test func aRaceFromAScriptSurvivesAnEncodeAndDecode() throws {
        let race = ActorRaceState(race: FormID(0x000C_DD84), base: FormID(0x0001_2345))
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(
                key: bandit, cell: .exterior(CellCoordinate(x: 5, y: -24)),
                components: [LeveledRollState(playerLevel: 12).erased, race.erased]
            )],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot[bandit]?.component(ActorRaceState.self) == race)
        #expect(file.snapshot[bandit]?.frozenLeveledRoll?.race == race.race)
        #expect(file.snapshot == original)
    }

    @Test func aTemporaryBaseSurvivesAnEncodeAndDecode() throws {
        let temporary = TemporaryActorBase(base: .generated(7))
        let placed = PlacedTemporaryBase(base: .generated(5))
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(
                key: bandit, cell: .exterior(CellCoordinate(x: 5, y: -24)),
                components: [temporary.erased, placed.erased]
            )],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot[bandit]?.component(TemporaryActorBase.self) == temporary)
        #expect(file.snapshot[bandit]?.component(PlacedTemporaryBase.self) == placed)
        #expect(file.snapshot == original)
    }

    @Test func noFrozenLevelWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("LVRL".utf8)) == nil)
        #expect(data.range(of: Data("LVPK".utf8)) == nil)
        #expect(data.range(of: Data("TABS".utf8)) == nil)
    }

    /// The race chunk alone names the cell of its actor.
    @Test func aRaceWithoutARollKeepsItsCell() throws {
        let race = ActorRaceState(race: FormID(0x000C_DD84), base: FormID(0x0001_2345))
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(
                key: bandit, cell: .exterior(CellCoordinate(x: 5, y: -24)),
                components: [race.erased]
            )],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot == original)
    }
}
