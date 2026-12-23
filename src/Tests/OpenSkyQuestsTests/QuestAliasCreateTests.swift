// The "Create Reference to Object" alias fill over synthetic `QuestFixture` bytes.

import Foundation
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
@Suite("Quest alias creation")
struct QuestAliasCreateTests {
    private let quest = FormID(0x0100)
    private let marker = ReferenceKey.plugin(name: "test.esm", objectID: 0x0500)

    /// A marker alias, then an alias that creates base 0x0700 at it, or in it with
    /// `inside`.
    private func runtime(_ store: WorldStateStore, inside: Bool = false) throws -> QuestRuntime {
        let createAt: UInt32 = inside ? 0x8000_0000 : 0
        let quests = try QuestFixture.store(QuestFixture.record(
            formID: 0x0100,
            fields: QuestFixture.editorID("MQ101")
                + QuestFixture.general(flags: 0, type: 1)
                + QuestFixture.stage(10, flags: 0x02)
                + QuestFixture.logEntry(text: "start")
                + QuestFixture.marker("ANAM")
                + QuestFixture.alias(
                    id: 0, name: "StartMarker", fill: QuestFixture.word("ALFR", 0x0500)
                )
                + QuestFixture.alias(
                    id: 1, name: "Headsman", fill: QuestFixture.word("ALCO", 0x0700),
                    extras: QuestFixture.word("ALCA", createAt) + QuestFixture.word("ALCL", 2)
                )
        ))
        return QuestRuntime(store: store, quests: quests)
    }

    @Test func aCreatedReferenceFillsItsAliasAtTheAnchor() throws {
        var quests = try runtime(WorldStateStore())
        var asked: [QuestAliasCreation] = []
        quests.referenceCreator = { creation in
            asked.append(creation)
            return .generated(7)
        }
        try quests.startQuest(quest)
        #expect(asked == [QuestAliasCreation(
            aliasID: 1, base: FormID(0x0700), anchor: marker, levelModifier: 2
        )])
        #expect(quests.aliasReference(alias: 1, in: quest) == .generated(7))
    }

    /// The created object links to its anchor for as long as the quest runs.
    @Test func aCreatedReferenceLinksToItsAnchorUntilTheQuestEnds() throws {
        let store = WorldStateStore()
        var quests = try runtime(store)
        quests.referenceCreator = { _ in .generated(7) }
        try quests.startQuest(quest)
        #expect(quests.aliasResolution().createdLink(of: .generated(7)) == marker)
        #expect(quests.aliasResolution().createdLink(of: marker) == nil)
        let loaded = QuestAliasResolution(defaults: quests.quests, snapshot: store.snapshot())
        #expect(loaded.createdLink(of: .generated(7)) == marker)
        _ = try quests.stopQuest(quest)
        #expect(quests.aliasResolution().createdLink(of: .generated(7)) == nil)
    }

    @Test func withoutACreatorTheAliasStaysEmptyAndTheQuestStarts() throws {
        let quests = try runtime(WorldStateStore())
        try quests.startQuest(quest)
        #expect(try quests.state(of: quest).isRunning)
        #expect(quests.aliasReference(alias: 1, in: quest) == nil)
    }

    @Test func createInAsksForAnItemInsideItsTarget() throws {
        let quests = try runtime(WorldStateStore(), inside: true)
        let record = try #require(quests.quests.quest(quest))
        let result = QuestAliasFiller.fill(record, resolver: quests.quests.resolver)
        #expect(result.creations.map(\.isInsideAnchor) == [true])
        #expect(result.creations.map(\.anchor) == [marker])
    }

    /// The first result of a leveled list is created, and an empty roll fails the alias.
    @Test(arguments: [UInt32(0x0701), nil])
    func aLeveledObjectIsRolledDuringTheFill(rolled: UInt32?) throws {
        var quests = try runtime(WorldStateStore())
        var search = QuestReferenceSearch(
            references: RuntimeReferenceIndex(entries: []), origin: nil,
            context: ConditionContext()
        )
        search.rolledObject = { _ in rolled.map { FormID($0) } }
        quests.referenceSearch = { search }
        var asked: [FormID] = []
        quests.referenceCreator = { creation in
            asked.append(creation.base)
            return .generated(7)
        }
        if rolled == nil {
            #expect(throws: QuestError.self) { try quests.startQuest(quest) }
        } else {
            try quests.startQuest(quest)
        }
        #expect(asked == rolled.map { [FormID($0)] } ?? [])
    }
}
