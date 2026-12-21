// The tag rules of a magic effect's description, from the CK wiki's Magic Effect page.

import OpenSkyGameData
import Testing

struct MagicDescriptionTextTests {
    private let values = MagicDescriptionText.Values(magnitude: 25, duration: 60, area: 15)

    /// The text as the movie shows it, without the markup.
    private func plain(_ html: String) -> String {
        html.replacing(Self.fontStart, with: "")
            .replacing("</font>", with: "")
    }

    private static let fontStart =
        "<font face='$EverywhereMediumFont' size='20' color='#FFFFFF'>"

    @Test func theMarkupStandsAroundTheNumberOnly() {
        #expect(
            MagicDescriptionText.filled("Heals <mag> points", values: values)
                == "Heals \(Self.fontStart)25</font> points"
        )
        #expect(MagicDescriptionText.highlighted("").isEmpty)
    }

    @Test func theValueTagsShowTheirNumbers() {
        let text = MagicDescriptionText.filled(
            "Deals <mag> points for <dur> seconds in <area> feet.", values: values
        )
        #expect(plain(text) == "Deals 25 points for 60 seconds in 15 feet.")
    }

    @Test func aValueTheEffectLacksShowsNothing() {
        let none = MagicDescriptionText.Values(magnitude: nil, duration: nil, area: nil)
        #expect(MagicDescriptionText.filled("A<mag>B<DUR>C<area>", values: none) == "ABC")
    }

    @Test func aGlobalShowsItsValueOrNothing() {
        let text = MagicDescriptionText.filled(
            "<Global=GameHour> and <global=Missing> and <global>", values: values
        ) { $0 == "GameHour" ? 12.7 : nil }
        #expect(plain(text) == "12 and  and ")
    }

    @Test func anOtherTagShowsItsNameUpToADotOrEquals() {
        let text = MagicDescriptionText.filled(
            "<Hello, Dragonborn>. <E = MC squared> <Alias.Name=X>", values: values
        )
        #expect(plain(text) == "Hello, Dragonborn. E  Alias")
    }

    @Test func anUnclosedTagStaysAsWritten() {
        #expect(MagicDescriptionText.filled("Heals <mag", values: values) == "Heals <mag")
    }

    @Test func numbersAreCutToWholeNumbers() {
        #expect(MagicDescriptionText.number(10) == "10")
        #expect(MagicDescriptionText.number(0.5) == "0")
        #expect(MagicDescriptionText.number(7.9) == "7")
        #expect(MagicDescriptionText.number(-7.9) == "-7")
        #expect(MagicDescriptionText.number(.infinity) == "0")
    }
}
