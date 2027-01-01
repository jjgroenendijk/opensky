// The loaded and the outside candidates of one Find Matching Reference alias form one
// list, so "Closest" compares both (docs/skyrim/quests/alias-search.md#find-matching-reference).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyWorldState
import Testing

extension QuestMatchingAliasTests {
    /// The time is checked after every 5 candidates, and the search goes on from the next one.
    @Test func aSearchGoesOnFromTheSameCandidate() throws {
        let world = try search((0 ..< 12).map { index in
            try reference(
                0x1000 + index, base: index == 11 ? chairBase : tableBase, x: Float(index)
            )
        })
        let alias = QuestFixture.alias(
            id: 0, name: "Chair", flags: 0x2020, extras: isID(chairBase)
        )
        let quests = try runtime(aliases: alias, search: world)
        #expect(try !quests.continueStart(quest, event: nil) { false })
        #expect(try !quests.continueStart(quest, event: nil) { false })
        #expect(try quests.continueStart(quest, event: nil) { false })
        #expect(try quests.aliasState(of: quest).reference(forAlias: 0) == key(0x100B))
    }

    @Test func closestComparesTheLoadedAndTheOutsideMatches() throws {
        var world = try search([reference(0x1000, base: chairBase, x: 500)])
        world.persistent = try RuntimeReferenceIndex(entries: [
            reference(0x2000, base: chairBase, x: 100)
        ])
        let alias = QuestFixture.alias(id: 0, name: "Chair", flags: 0x2000, extras: isID(chairBase))
        let quests = try runtime(aliases: alias, search: world)
        try quests.startQuest(quest)
        #expect(try quests.aliasState(of: quest).reference(forAlias: 0) == key(0x2000))
    }

    /// A loaded reference that also sits in the persistent index keeps its loaded answer.
    @Test func aLoadedMatchInThePersistentIndexStillFills() throws {
        var world = try search([reference(0x1000, base: chairBase, x: 500)])
        world.persistent = try RuntimeReferenceIndex(entries: [
            reference(0x1000, base: chairBase, x: 500)
        ])
        let alias = QuestFixture.alias(id: 0, name: "Chair", extras: isID(chairBase))
        let quests = try runtime(aliases: alias, search: world)
        try quests.startQuest(quest)
        #expect(try quests.aliasState(of: quest).reference(forAlias: 0) == key(0x1000))
    }

    /// A pass of a new game ignores reservations, and a later pass does not. The mark alone
    /// says which one it is. A running quest keeps its state in both.
    @Test(arguments: [true, false])
    func onlyAPassWithoutTheMarkIgnoresReservations(isMarked: Bool) throws {
        let world = try search([reference(0x1000, base: chairBase, x: 0)])
        let mine = QuestFixture.alias(
            id: 0, name: "Mine", flags: 0x1, fill: QuestFixture.word("ALFR", 0x1000)
        )
        let chair = QuestFixture.alias(id: 0, name: "Chair", flags: 0x20, extras: isID(chairBase))
        let store = try QuestFixture.store(QuestFixture.record(
            formID: 0x0200, fields: QuestFixture.editorID("Holder") + QuestFixture.general()
                + QuestFixture.stage(10) + QuestFixture.logEntry() + mine
        ) + QuestFixture.record(
            formID: 0x0100,
            fields: QuestFixture.editorID("Seeker") + QuestFixture.general(flags: 0x0001) + chair
        ))
        var quests = QuestRuntime(store: WorldStateStore(), quests: store)
        quests.referenceSearch = { world }
        try quests.startQuest(FormID(0x0200))
        try quests.setStage(10, on: FormID(0x0200))
        let running = try quests.state(of: FormID(0x0200))
        if isMarked {
            var state = StoryManagerState()
            state.isNewGamePassDone = true
            quests.store.set(state, for: .player)
        }
        _ = quests.runSessionStart(starter: nil)
        #expect(try quests.state(of: FormID(0x0100)).isRunning == !isMarked)
        #expect(try quests.state(of: FormID(0x0200)) == running)
    }
}
