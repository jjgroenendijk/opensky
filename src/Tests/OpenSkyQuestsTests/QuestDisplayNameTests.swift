// Alias display names: set on entering an alias with ALDN or flag 0x4000, kept by the first
// quest, and removed on leaving only under flag 0x20000 (docs/skyrim/quests/flags.md).

import Foundation
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct QuestDisplayNameTests {
    private let first = FormID(0x0100)
    private let second = FormID(0x0101)
    private let sword = ReferenceKey.plugin(name: "test.esm", objectID: 0x0500)
    private let shield = ReferenceKey.plugin(name: "test.esm", objectID: 0x0501)
    private let message = FormID(0x0900)

    private func alias(flags: UInt32, named: Bool, fill: UInt32 = 0x0500) -> Data {
        QuestFixture.alias(
            id: 0, name: "Item", flags: flags, fill: QuestFixture.word("ALFR", fill),
            extras: named ? QuestFixture.word("ALDN", 0x0900) : Data()
        )
    }

    private func runtime(_ first: Data, _ second: Data = Data()) throws -> QuestRuntime {
        try QuestRuntime(
            store: WorldStateStore(),
            quests: QuestFixture.store(
                QuestFixture.record(formID: 0x0100, fields: QuestFixture.editorID("First") + first)
                    + QuestFixture.record(
                        formID: 0x0101, fields: QuestFixture.editorID("Second") + second
                    )
            )
        )
    }

    @Test(arguments: [
        (UInt32(0), true, true), (0x4000, false, true), (0x4000, true, true), (0, false, false)
    ])
    func aReferenceEnteringTheAliasGetsAName(flags: UInt32, named: Bool, gets: Bool) throws {
        let quests = try runtime(alias(flags: flags, named: named))
        try quests.startQuest(first)
        let expected = QuestDisplayName(message: named ? message : nil, quest: first, run: 1)
        #expect(quests.displayName(of: sword) == (gets ? expected : nil))
    }

    @Test func theFirstQuestsNameWins() throws {
        let quests = try runtime(alias(flags: 0, named: true), alias(flags: 0x4000, named: false))
        try quests.startQuest(first)
        try quests.startQuest(second)
        #expect(quests.displayName(of: sword)?.quest == first)
    }

    /// Without 0x20000 the name stays after the stop. The next run binds it to itself.
    @Test func aNewRunBindsTheNameAgain() throws {
        let quests = try runtime(alias(flags: 0, named: true))
        try quests.startQuest(first)
        try quests.stopQuest(first)
        #expect(quests.displayName(of: sword)?.run == 1)
        try quests.startQuest(first)
        #expect(quests.displayName(of: sword)?.run == 2)
    }

    @Test func clearNameWhenRemovedTakesTheNameAway() throws {
        let quests = try runtime(alias(flags: 0x20000, named: true))
        try quests.startQuest(first)
        try quests.forceAlias(0, to: shield, on: first)
        #expect(quests.displayName(of: sword) == nil)
        #expect(quests.displayName(of: shield)?.message == message)
        try quests.stopQuest(first)
        #expect(quests.displayName(of: shield) == nil)
    }

    /// A name set only by 0x4000 has no MESG, so 0x20000 never removes it.
    @Test func aStoredTextNameStaysWithClearNameWhenRemoved() throws {
        let quests = try runtime(alias(flags: 0x24000, named: false))
        try quests.startQuest(first)
        try quests.stopQuest(first)
        #expect(quests.displayName(of: sword)?.message == nil)
        #expect(quests.displayName(of: sword) != nil)
    }
}
