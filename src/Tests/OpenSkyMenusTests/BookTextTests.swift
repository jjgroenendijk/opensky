// The engine's pass over a book's text before the page movie gets it.

@testable import OpenSkyMenus
import Testing

struct BookTextTests {
    @Test func aCarriageReturnBecomesASpaceAndALineFeedStays() {
        #expect(BookText("A\r\nB\rC\n").text == "A \nB C\n")
    }

    @Test func quotesInsideATagBecomeSingleQuotes() {
        let text = BookText("<p align=\"center\">\"Hi\"</p>")
        #expect(text.text == "<p align='center'>\"Hi\"</p>")
    }

    /// The picture path is lowercased with back slashes; the scheme keeps its spelling.
    @Test func aPicturePathIsLoweredAndListed() {
        let text = BookText(
            "<img src=\"img://Textures/Books/L_letter.png\">ate <img src='x.png'>"
        )
        #expect(text.text == "<img src='img://textures\\books\\l_letter.png'>ate <img src='x.png'>")
        #expect(text.pictures == ["img://textures\\books\\l_letter.png"])
        #expect(BookText.archivePath(of: text.pictures[0]) == "textures\\books\\l_letter.png")
    }
}
