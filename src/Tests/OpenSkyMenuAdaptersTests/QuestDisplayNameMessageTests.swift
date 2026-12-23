// A quest alias's display name is built from its MESG, with <BaseName> put in, and falls
// back to the base name when the MESG is gone (docs/skyrim/ui/journal.md#display-names).

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyQuestsInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct QuestDisplayNameMessageTests {
    private typealias Fixture = ESMFixture
    private let host = MenuHost()
    private let records = FakeMenuRecords()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private static let sword = ReferenceKey.plugin(name: "base.esm", objectID: 0x70)

    init() throws {
        let message = Fixture.recordBytes("MESG", formID: 0x50, fields: [
            ("FULL", Fixture.zstring("Old <BaseName>"))
        ])
        records.presentationRecords = try PresentationRecordStore(
            plugins: [("base.esm", Fixture.plugin(records: [message]))]
        )
        records.questStore = try QuestFixture.store(
            QuestFixture.record(formID: 0x0100, fields: QuestFixture.editorID("Find"))
        )
        host.menuRecords = records
        host.fakeScripts.bridge = bridge
    }

    private func name(message: FormID?) -> String? {
        host.fakeWorldState.componentResult = QuestDisplayName(
            message: message, quest: FormID(0x0100), run: 1
        )
        return MessageWorldAdapter(game: host, now: { Date() })
            .questDisplayName(of: Self.sword, baseName: "Iron Sword")
    }

    @Test func theMessageTextNamesTheReference() {
        bridge.referenceKeyResult = .plugin(name: "base.esm", objectID: 0x50)
        #expect(name(message: FormID(0x50)) == "Old Iron Sword")
    }

    @Test func withoutAMessageTheBaseNameIsTheText() {
        #expect(name(message: nil) == "Iron Sword")
    }

    @Test func aMissingMessageShowsNoName() {
        #expect(name(message: FormID(0x50)) == nil)
    }

    /// A record's message is named in the quest's own plugin, and keeps its tags.
    @Test func aQuestsMessageKeepsItsTags() {
        let messages = MessageWorldAdapter(game: host, now: { Date() })
        #expect(messages.displayMessage(FormID(0x50), of: FormID(0x0100)) == nil)
        bridge.referenceKeyResult = .plugin(name: "base.esm", objectID: 0x50)
        #expect(messages.displayMessage(FormID(0x50), of: FormID(0x0100)) == "Old <BaseName>")
        #expect(messages.text(
            of: QuestDisplayName(message: FormID(0x50), quest: FormID(0x0999), run: 1),
            baseName: "Iron Sword"
        ) == nil)
    }
}
