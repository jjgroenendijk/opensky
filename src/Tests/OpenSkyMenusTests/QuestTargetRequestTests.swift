// Which objective targets reach the map: shown, unfinished, and passing QSTA.

import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyQuestsInterface
import Testing

struct QuestTargetRequestTests {
    private static func quest() throws -> Quest {
        try QuestFixture.quest(
            formID: 0x10,
            fields: QuestFixture.objective(10) + QuestFixture.target(alias: 1)
                + QuestFixture.target(alias: 2) + QuestFixture.objective(20)
                + QuestFixture.target(alias: 1)
        )
    }

    @Test
    func onlyShownObjectivesAskAndFailedConditionsHide() throws {
        let state = QuestRuntimeState(
            isRunning: true, objectives: [QuestObjectiveState(index: 10, isDisplayed: true)]
        )
        var asked: [Int32] = []
        let requests = try QuestTargetResolver.requests(
            quest: Self.quest(), state: state, text: { "Objective \($0.index)" },
            conditionsPass: { target in
                asked.append(target.aliasID)
                return target.aliasID == 1
            }
        )
        #expect(asked == [1, 2])
        #expect(requests.map(\.aliasID) == [1, 2])
        #expect(requests.map(\.conditionsPass) == [true, false])
        let markers = QuestTargetResolver.resolve(
            requests,
            alias: { _, alias in
                ReferenceKey(resolved: ResolvedFormID(
                    plugin: "Skyrim.esm",
                    objectID: UInt32(alias)
                ))
            },
            place: { _ in .placed(position: SIMD3(0, 0, 0), cell: nil) }
        )
        #expect(markers.map(\.anchor) == [ReferenceKey(resolved: ResolvedFormID(
            plugin: "Skyrim.esm",
            objectID: 1
        ))])
    }

    /// A misc quest's targets need the journal's misc switch; other quests do not.
    @Test
    func theMiscSwitchHidesOnlyMiscTargets() throws {
        let state = QuestRuntimeState(
            isRunning: true, objectives: [QuestObjectiveState(index: 10, isDisplayed: true)]
        )
        let fields = QuestFixture.objective(10) + QuestFixture.target(alias: 1)
        let favour = try QuestFixture.quest(
            formID: 0x11, fields: QuestFixture.general(type: 6) + fields
        )
        let requests = { (quest: Quest, shows: Bool) in
            QuestTargetResolver.requests(
                quest: quest, state: state, showsMisc: shows, text: { _ in "" },
                conditionsPass: { _ in true }
            ).count
        }
        #expect(requests(favour, true) == 1)
        #expect(requests(favour, false) == 0)
        #expect(try requests(Self.quest(), false) == 2)
    }

    @Test
    func aCompletedObjectiveShowsNoTarget() throws {
        let state = QuestRuntimeState(
            isRunning: true,
            objectives: [QuestObjectiveState(index: 10, isDisplayed: true, isCompleted: true)]
        )
        let requests = try QuestTargetResolver.requests(
            quest: Self.quest(), state: state, text: { _ in "" }, conditionsPass: { _ in true }
        )
        #expect(requests.isEmpty)
    }

    @Test
    func aFailedObjectiveAndAnEndedQuestShowNoTarget() throws {
        let shown = QuestObjectiveState(index: 10, isDisplayed: true)
        let states = [
            QuestRuntimeState(isRunning: true, objectives: [
                QuestObjectiveState(index: 10, isDisplayed: true, isFailed: true)
            ]),
            QuestRuntimeState(isRunning: true, isCompleted: true, objectives: [shown]),
            QuestRuntimeState(isRunning: true, objectives: [shown], isFailed: true)
        ]
        let quest = try Self.quest()
        for state in states {
            #expect(QuestTargetResolver.requests(
                quest: quest, state: state, text: { _ in "" }, conditionsPass: { _ in true }
            ).isEmpty)
        }
    }

    /// The ignore-locks bit rides along to the marker; a target that is the player
    /// shows nothing.
    @Test
    func theLockBitReachesTheMarkerAndThePlayerIsNeverATarget() throws {
        let quest = try QuestFixture.quest(
            formID: 0x10,
            fields: QuestFixture.objective(10) + QuestFixture.target(alias: 1, ignoresLocks: true)
                + QuestFixture.target(alias: 2)
        )
        let state = QuestRuntimeState(
            isRunning: true, objectives: [QuestObjectiveState(index: 10, isDisplayed: true)]
        )
        let requests = QuestTargetResolver.requests(
            quest: quest, state: state, text: { _ in "" }, conditionsPass: { _ in true }
        )
        #expect(requests.map(\.ignoresLocks) == [true, false])
        let markers = QuestTargetResolver.resolve(
            requests,
            alias: { _, alias in alias == 1 ? .plugin(name: "skyrim.esm", objectID: 5) : .player },
            place: { _ in .placed(position: .zero, cell: nil) }
        )
        #expect(markers.map(\.ignoresLocks) == [true])
    }
}
