// DIAL decoder tests over synthetic bytes. Layout: UESP DIAL and xEdit
// dev-4.1.6 `wbRecord(DIAL, ...)`.

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct DialogueTopicRecordTests {
    @Test func decodesTopicLinksCategoryAndSubtype() throws {
        let fields = DialogueFixture.editorID("MQ101Greeting")
            + DialogueFixture.inlineText("FULL", "Any news?")
            + DialogueFixture.priority(75.5)
            + DialogueFixture.word("BNAM", 0x400)
            + DialogueFixture.word("QNAM", 0x500)
            + DialogueFixture.topicData(repeatsAll: true, category: 3, legacySubtype: 79)
            + DialogueFixture.subtype("HELO")
            + DialogueFixture.word("TIFC", 2)
        let topic = try DialogueFixture.topic(fields)

        #expect(topic.editorID == "MQ101Greeting")
        #expect(topic.name == .inline("Any news?"))
        #expect(topic.priority == 75.5)
        #expect(topic.owningBranch == FormID(0x400))
        #expect(topic.owningQuest == FormID(0x500))
        #expect(topic.doAllBeforeRepeating)
        #expect(topic.category == .miscellaneous)
        #expect(topic.legacySubtype == 79)
        #expect(topic.subtype == "HELO")
        #expect(topic.declaredInfoCount == 2)
        #expect(topic.skipped.isEmpty)
    }

    /// The subtype decides the category; the `DATA` byte counts only without one.
    @Test func theCategoryComesFromTheSubtype() throws {
        let cases: [(String, DialogueTopic.Category)] = [
            ("CUST", .player), ("FVDL", .favor), ("SCEN", .scene), ("ATCK", .combat),
            ("SHOW", .favors), ("ALIL", .detection), ("TRAV", .service), ("GBYE", .miscellaneous),
            ("FMAT", .favors), ("FMDR", .favors), ("FMLX", .favors), ("FMNT", .favors),
            ("FMRT", .favors), ("FMXL", .favors)
        ]
        for (subtype, category) in cases {
            let topic = try DialogueFixture.topic(
                DialogueFixture.topicData(category: 3) + DialogueFixture.subtype(subtype)
            )
            #expect(topic.category == category, "\(subtype)")
        }
        let bare = try DialogueFixture.topic(DialogueFixture.topicData(category: 3))
        #expect(bare.category == .combat)
        let unknown = try DialogueFixture.topic(
            DialogueFixture.topicData(category: 5) + DialogueFixture.subtype("ZZZZ")
        )
        #expect(unknown.category == .detection)
    }

    @Test func decodesCompressedTopic() throws {
        let bytes = DialogueFixture.topicRecord(
            fields: DialogueFixture.editorID("CompressedTopic")
                + DialogueFixture.priority(50)
                + DialogueFixture.topicData(),
            compressed: true
        )
        let topic = try DialogueTopic(record: DialogueFixture.parse(bytes))
        #expect(topic.editorID == "CompressedTopic")
        #expect(topic.priority == 50)
    }

    @Test func talliesMalformedAndUnknownFieldsWithoutThrowing() throws {
        let topic = try DialogueFixture.topic(
            ESMFixture.field("PNAM", Data([1]))
                + ESMFixture.field("ZZZZ", Data())
                + DialogueFixture.editorID("StillUsable")
        )
        #expect(topic.editorID == "StillUsable")
        #expect(topic.skipped.total == 2)
        #expect(topic.skipped.counts[.malformedField("PNAM")] == 1)
        #expect(topic.skipped.counts[.unknownField("ZZZZ")] == 1)
    }
}
