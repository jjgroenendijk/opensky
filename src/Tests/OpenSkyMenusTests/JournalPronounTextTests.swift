// The pronoun, short name, gender, and race subtags of the Creation Kit wiki "Text Replacement"
// page.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@Suite("Journal pronoun text")
struct JournalPronounTextTests {
    private func quest() throws -> Quest {
        try QuestFixture.quest(
            fields: QuestFixture.editorID("MQTest")
                + QuestFixture.general(type: 2)
                + QuestFixture.alias(id: 0, name: "Bob")
                + QuestFixture.alias(id: 1, name: "Ann")
        )
    }

    private func naming() -> QuestAliasNaming {
        var naming = QuestAliasNaming(
            name: { _, aliasID in aliasID == 0 ? "Bob" : "Ann" },
            isFemale: { _, aliasID in aliasID == 1 }
        )
        naming.player = AliasFill(name: "Hero", isFemale: true)
        return naming
    }

    @Test
    func pronounTagsFollowTheFillsSex() throws {
        let text = "<Alias=Bob> ate <Alias.PronounPos=Bob> sandwich. "
            + "<Alias.PronounCap=Bob> was happy."
        #expect(try naming()
            .substituting(text, in: quest()) == "Bob ate his sandwich. He was happy.")
        #expect(try naming().substituting("<Alias.PronounObj=Ann>", in: quest()) == "her")
        #expect(try naming().substituting("<Alias.PronounRef=Ann>", in: quest()) == "herself")
    }

    @Test
    func thePlayerNeedsNoAlias() throws {
        #expect(
            try naming().substituting("<Alias=Player> and <Alias.Pronoun=Player>", in: quest())
                == "Hero and she"
        )
    }

    @Test
    func aPronounOfAnUnknownSexShowsTheInvalidTagText() throws {
        let naming = QuestAliasNaming { _, _ in "Bob" }
        #expect(try naming.substituting("<Alias.Pronoun=Bob>", in: quest()) == "[...]")
    }

    @Test
    func aShortNameFallsBackToTheFullName() throws {
        var naming = naming()
        naming.shortName = { _, aliasID in aliasID == 0 ? "Bobby" : "" }
        #expect(try naming.substituting("<Alias.ShortName=Bob>", in: quest()) == "Bobby")
        #expect(try naming.substituting("<Alias.ShortName=Ann>", in: quest()) == "Ann")
        #expect(try naming.substituting("<Alias.ShortName=Player>", in: quest()) == "Hero")
    }

    @Test
    func genderAndRaceDescribeTheFill() throws {
        var naming = naming()
        naming.raceName = { _, aliasID in aliasID == 0 ? "Nord" : nil }
        naming.player?.race = "Khajiit"
        #expect(try naming.substituting("<Alias.Gender=Bob>", in: quest()) == "male")
        #expect(try naming.substituting("<Alias.GenderCap=Ann>", in: quest()) == "Female")
        #expect(try naming.substituting("<Alias.Race=Bob>", in: quest()) == "Nord")
        #expect(try naming.substituting("<Alias.Race=Player>", in: quest()) == "Khajiit")
        #expect(try naming.substituting("<Alias.Race=Ann>", in: quest()) == "[...]")
    }
}
