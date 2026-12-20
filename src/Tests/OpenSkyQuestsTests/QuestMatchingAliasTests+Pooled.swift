// The loaded and the outside candidates of one Find Matching Reference alias form one
// list, so "Closest" compares both (docs/skyrim/quests/alias-search.md#find-matching-reference).

import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyWorldState
import Testing

extension QuestMatchingAliasTests {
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
}
