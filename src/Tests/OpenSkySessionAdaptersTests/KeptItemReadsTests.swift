// A holder has the item of a reference only while the game keeps that reference.
// See docs/skyrim/scripting/condition-functions-world.md#reference-state.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct KeptItemReadsTests {
    private static let sword = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
    private static let chest = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x30)
    private let host = SessionHost()

    private func holds(_ reference: ReferenceKey = sword, copyOf: ReferenceKey? = nil) -> Bool {
        var copy = ItemCopy()
        copy.reference = ItemReference(key: copyOf ?? reference, count: 1)
        host.fakeWorldState.componentResult = ItemCopyState(copies: [0x700: [copy]])
        return KeptItemReads(game: host).holds(Self.chest, itemOf: reference)
    }

    private func place(isPersistent: Bool) throws {
        let record = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x20,
            data: ESMFixture.field("NAME", Data([0, 7, 0, 0]))
                + ESMFixture.field("DATA", Data(count: 24))
        )))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.sword, formID: FormID(0x20), isPersistent: isPersistent,
            record: .reference(record)
        )
    }

    @Test func aPersistentReferenceIsKept() throws {
        try place(isPersistent: true)
        #expect(holds())
        #expect(host.fakeWorldState.componentCalls == [Self.chest])
        #expect(!holds(copyOf: Self.chest))
    }

    @Test func aTemporaryReferenceNeedsAnAliasOrAScript() throws {
        try place(isPersistent: false)
        #expect(!holds())

        let script = FakePapyrusWorldRuntimePort()
        host.fakeScripts.runtime = script
        #expect(!holds())
        script.isUsedByScriptResult = true
        #expect(holds())
        #expect(script.isUsedByScriptCalls == [Self.sword, Self.sword])

        host.fakeScripts.runtime = nil
        let quests = FakeQuestRuntimePort()
        let quest = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x40)
        quests.aliasResolutionResult = QuestAliasResolution(defaults: nil, tables: [
            quest: QuestAliasState(fills: [QuestAliasFill(aliasID: 0, reference: Self.sword)])
        ])
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.questRuntime = quests
        host.fakeScripts.bridge = bridge
        #expect(holds())
    }

    @Test func aReferenceMadeInPlayIsKept() {
        #expect(holds(.generated(4)))
    }

    @Test func aHolderWithNoCopiesHoldsNothing() {
        host.fakeWorldState.componentResult = nil
        #expect(!KeptItemReads(game: host).holds(Self.chest, itemOf: Self.sword))
    }

    /// A condition reads the live store, so it follows a later pickup.
    @Test func aConditionReadsTheHolder() throws {
        let resolution = ReferenceConditionReads(game: host)
            .referenceFacts(of: RuntimeReferenceIndex(entries: []))
        try place(isPersistent: true)
        #expect(holds())
        #expect(resolution.holds(Self.chest, itemOf: Self.sword))
        host.fakeWorldState.componentResult = nil
        #expect(!resolution.holds(Self.chest, itemOf: Self.sword))
        #expect(resolution.facts(of: Self.sword) == nil)
    }
}
