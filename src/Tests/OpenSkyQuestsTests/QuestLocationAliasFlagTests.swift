// The reserved and cleared tests of location aliases (docs/skyrim/quests/flags.md).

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
struct QuestLocationAliasFlagTests {
    private let town = ResolvedFormID(plugin: "Test.esm", objectID: 0x0500)

    private func locations() throws -> LocationStore {
        let record = ESMFixture.record(
            "LCTN", formID: 0x0500, data: ESMFixture.field("EDID", ESMFixture.zstring("Town"))
        )
        return try LocationStore(plugins: [("Test.esm", ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("LCTN", contents: record)
        ))])
    }

    private func search(cleared: Bool) -> QuestReferenceSearch {
        var registry = ConditionFunctionRegistry()
        ConditionFunctions.installCore(into: &registry)
        let references = RuntimeReferenceIndex(entries: [])
        var context = ConditionContext()
        context.references = references
        var search = QuestReferenceSearch(
            references: references, origin: SIMD3(0, 0, 0), context: context.using(registry)
        ) { _ in false }
        search.isLocationCleared = { _ in cleared }
        return search
    }

    private func runtime(_ records: Data, cleared: Bool = false) throws -> QuestRuntime {
        var runtime = try QuestRuntime(
            store: WorldStateStore(), quests: QuestFixture.store(records), locations: locations()
        )
        let found = search(cleared: cleared)
        runtime.referenceSearch = { found }
        return runtime
    }

    private func townAlias(flags: UInt32) -> Data {
        QuestFixture.alias(
            id: 0, name: "Town", location: true, flags: flags,
            fill: QuestFixture.word("ALFL", 0x0500)
        )
    }

    /// One quest reserves the town. A second quest takes it only with allow reserved.
    @Test(arguments: [(UInt32(0), false), (UInt32(0x200), true)])
    func aReservedLocationFillsOnlyWithAllowReserved(flags: UInt32, fills: Bool) throws {
        let quests = try runtime(
            QuestFixture.record(
                formID: 0x0100, fields: QuestFixture.editorID("Holder") + townAlias(flags: 0x1)
            ) + QuestFixture.record(
                formID: 0x0101, fields: QuestFixture.editorID("Second") + townAlias(flags: flags)
            )
        )
        try quests.startQuest(FormID(0x0100))

        if fills {
            try quests.startQuest(FormID(0x0101))
            #expect(try quests.aliasState(of: FormID(0x0101)).location(forAlias: 0) == town)
        } else {
            #expect(throws: QuestError.self) { try quests.startQuest(FormID(0x0101)) }
        }
    }

    /// An event's cleared location fills the alias only with allow cleared.
    @Test(arguments: [(UInt32(0), false), (UInt32(0x10000), true)])
    func aClearedEventLocationFillsOnlyWithAllowCleared(flags: UInt32, fills: Bool) throws {
        let alias = QuestFixture.alias(
            id: 0, name: "Place", location: true, flags: flags,
            fill: QuestFixture.word("ALFE", FourCC("CLRL").rawValue)
                + QuestFixture.word("ALFD", UInt32(StoryEventData.Member.location1.rawValue))
        )
        let quests = try runtime(
            QuestFixture.record(formID: 0x0100, fields: QuestFixture.editorID("Clear") + alias),
            cleared: true
        )
        var event = StoryEventData(event: FourCC("CLRL"))
        event.location1 = town

        if fills {
            try quests.startQuest(FormID(0x0100), event: event)
            #expect(try quests.aliasState(of: FormID(0x0100)).location(forAlias: 0) == town)
        } else {
            #expect(throws: QuestError.self) { try quests.startQuest(FormID(0x0100), event: event) }
        }
    }

    /// A specific location is not tested for cleared.
    @Test func aSpecificLocationIgnoresCleared() throws {
        let quests = try runtime(
            QuestFixture.record(
                formID: 0x0100, fields: QuestFixture.editorID("Fixed") + townAlias(flags: 0)
            ),
            cleared: true
        )
        try quests.startQuest(FormID(0x0100))
        #expect(try quests.aliasState(of: FormID(0x0100)).location(forAlias: 0) == town)
    }
}
