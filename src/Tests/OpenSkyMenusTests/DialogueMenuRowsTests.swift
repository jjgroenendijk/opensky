// The rows of the topic list from synthetic records: which text a row reads, and which
// topic has no row (docs/skyrim/ui/dialogue-menu.md#text).

import Foundation
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenus
import Testing

@MainActor
struct DialogueMenuRowsTests {
    private static let topic: UInt32 = 0x100

    /// Only the records: the rows get their offers from the test.
    private struct Access: DialogueAccess {
        let dialogue: DialogueStore

        func topics(for _: ReferenceKey) -> DialogueSelection {
            .empty
        }

        func greeting(for _: ReferenceKey) -> DialogueTopicOffer? {
            nil
        }

        func hasBeenSaid(_: FormID) -> Bool {
            false
        }
    }

    private static func line(_ text: String) -> Data {
        DialogueFixture.response() + DialogueFixture.inlineText("NAM1", text)
    }

    private func rows(name: String, info: Data, shared: Data = Data()) throws -> [String] {
        let topicFields = DialogueFixture.editorID("Topic") + DialogueFixture.inlineText(
            "FULL", name
        )
        let infos = DialogueFixture.infoRecord(formID: 0x200, fields: info)
            + (shared.isEmpty ? Data() : DialogueFixture.infoRecord(formID: 0x201, fields: shared))
        let store = try DialogueFixture.store(
            dialogueChildren: DialogueFixture.topicRecord(formID: Self.topic, fields: topicFields)
                + DialogueFixture.topicChildren(parent: Self.topic, infos: infos)
        )
        let selection = DialogueSelection(
            offers: [DialogueTopicOffer(
                topic: FormID(Self.topic), info: FormID(0x200), considered: []
            )],
            rejected: [], tally: ConditionTally()
        )
        return DialogueMenuModel.rows(selection, runtime: Access(dialogue: store), strings: nil)
            .map(\.text)
    }

    @Test func aRowReadsThePromptBeforeTheName() throws {
        let prompt = DialogueFixture.inlineText("RNAM", "Any work?")
        #expect(try rows(name: "Work", info: prompt + Self.line("Yes.")) == ["Any work?"])
        #expect(try rows(name: "Work", info: Self.line("Yes.")) == ["Work"])
        #expect(try rows(name: "", info: Self.line("Yes.")) == ["Empty"])
    }

    /// A shared response lends its lines and never its prompt.
    @Test func aSharedPromptIsNotRead() throws {
        let shared = DialogueFixture.inlineText("RNAM", "Not this") + Self.line("Yes.")
        let info = DialogueFixture.word("DNAM", 0x201)
        #expect(try rows(name: "Work", info: info, shared: shared) == ["Work"])
    }

    @Test func aTopicWithNoSpokenLineHasNoRow() throws {
        #expect(try rows(name: "Work", info: DialogueFixture.infoData()).isEmpty)
        #expect(try rows(name: "Work", info: Self.line("")).isEmpty)
    }
}
