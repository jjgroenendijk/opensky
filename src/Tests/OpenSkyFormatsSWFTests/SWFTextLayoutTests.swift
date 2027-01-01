// Twip-space text layout tests (milestone 8.2.4): static-text record state
// inheritance and pen advances, edit-text line breaking, greedy word wrap,
// alignment, kerning, and missing-glyph accounting. Synthetic fonts built
// with SWFFontBodyBuilder.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFTextLayoutTests {
    private static func makeEditText(
        text: String,
        bounds: SWFRect = SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 2000),
        wordWrap: Bool = false,
        align: UInt8? = nil,
        html: Bool = false,
        indent: Int16 = 0
    ) throws -> SWFEditText {
        var builder = SWFEditTextBodyBuilder()
        builder.bounds = bounds
        builder.flags.hasText = true
        builder.flags.hasFont = true
        builder.flags.multiline = true
        builder.flags.wordWrap = wordWrap
        builder.fontID = 1
        builder.fontHeight = 1024 // scale 1: glyph units == twips
        builder.initialText = text
        builder.flags.html = html
        if let align {
            builder.flags.hasLayout = true
            builder.layout = SWFEditTextLayout(
                align: align, leftMargin: 0, rightMargin: 0, indent: indent, leading: 0
            )
        }
        return try SWFEditText.parse(tag: SWFTag(code: 37, body: builder.build()))
    }

    @Test func staticTextAdvancesPenAndInheritsState() throws {
        var builder = SWFTextBodyBuilder()
        builder.records = [
            SWFTextBodyBuilder.Record(
                fontID: 1,
                textHeight: 240,
                color: SWFColor(red: 255, green: 0, blue: 0, alpha: 255),
                xOffset: 100,
                yOffset: 300,
                glyphs: [
                    SWFTextBodyBuilder.Glyph(index: 0, advance: 200),
                    SWFTextBodyBuilder.Glyph(index: 1, advance: 180)
                ]
            ),
            // No font/color change: state inherits, new x offset resets pen.
            SWFTextBodyBuilder.Record(
                xOffset: 900,
                glyphs: [SWFTextBodyBuilder.Glyph(index: 0, advance: 150)]
            )
        ]
        let text = try SWFTextDefinition.parse(tag: SWFTag(code: 11, body: builder.build()))
        let layout = SWFTextLayout.staticText(text)
        #expect(layout.runs.count == 2)
        let first = layout.runs[0]
        #expect(first.fontID == 1)
        #expect(first.emTwips == 240)
        #expect(first.glyphs.map(\.x) == [100, 300])
        #expect(first.glyphs.map(\.y) == [300, 300])
        let second = layout.runs[1]
        #expect(second.fontID == 1)
        #expect(second.color == first.color)
        #expect(second.glyphs.map(\.x) == [900])
    }

    @Test func editTextLaysOutGlyphsWithKerning() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(text: "AB")
        let layout = SWFTextLayout.editText(text, font: font)
        #expect(layout.missingGlyphs == 0)
        let run = try #require(layout.runs.first)
        #expect(run.emTwips == 1024)
        #expect(run.glyphs.count == 2)
        // First baseline: bounds top + 40-twip gutter + ascent (scale 1 -> 800 twips).
        #expect(run.glyphs[0].y == 840)
        #expect(run.glyphs[0].x == 40)
        #expect(run.glyphs[1].x == 640, "the pair stays unkerned without a kerning attribute")
    }

    @Test func newlinesAdvanceTheBaseline() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(text: "A\nB")
        let layout = SWFTextLayout.editText(text, font: font)
        let run = try #require(layout.runs.first)
        #expect(run.glyphs.count == 2)
        // Line advance = ascent + descent + leading = 1000 twips at scale 1.
        #expect(run.glyphs[1].y - run.glyphs[0].y == 1000)
        #expect(run.glyphs[1].x == 40)
    }

    /// Bounds 2080 twips high fit two 1000-twip lines inside the gutters.
    @Test func aFirstLineShowsOnlyTheLinesThatFit() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(
            text: "A\nB\nA\nB", bounds: SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 2080)
        )
        let all = SWFTextLayout.editText(text, font: font)
        #expect(all.runs.first?.glyphs.count == 4)
        let window = SWFTextLayout.editText(text, font: font, firstLine: 1)
        #expect(window.lineCount == 4)
        #expect(window.visibleLineCount == 2)
        let run = try #require(window.runs.first)
        #expect(run.glyphs.map(\.glyphIndex) == [1, 0])
        #expect(run.glyphs[0].y == 840)
    }

    /// Bounds 2500 twips high fit two whole lines; the third line's top is inside the field,
    /// so it is drawn and cut at the bottom edge, but scrolling still counts two lines.
    @Test func aLineTheBottomEdgeCutsIsDrawnClipped() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(
            text: "A\nB\nA\nB", bounds: SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 2500)
        )
        let window = SWFTextLayout.editText(text, font: font, firstLine: 0)
        #expect(window.visibleLineCount == 2)
        #expect(window.clipBottom == 2500)
        let run = try #require(window.runs.first)
        #expect(run.glyphs.map(\.glyphIndex) == [0, 1, 0])
        let exact = try Self.makeEditText(
            text: "A\nB\nA\nB", bounds: SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 2080)
        )
        #expect(SWFTextLayout.editText(exact, font: font, firstLine: 0).clipBottom == nil)
    }

    /// The picture moves the pen by its width plus 2 pixels, and hangs 1 pixel below the
    /// baseline.
    @Test func anImageTakesItsWidthInTheLine() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(text: "")
        let image = SWFInlineImage(source: "E.png", width: 10, height: 20)
        let layout = SWFTextLayout.editText(
            text, font: font, content: "A\u{FFFC}B", images: [image]
        )
        let glyphs = try #require(layout.runs.first).glyphs
        #expect(glyphs.count == 2)
        let placed = try #require(layout.images.first)
        #expect(placed.image == image)
        #expect(placed.x == glyphs[0].x + 600)
        #expect(glyphs[1].x == placed.x + 240)
        #expect(placed.y == glyphs[0].y - 380)
    }

    @Test func wordWrapBreaksAtSpaces() throws {
        let font = try Self.makeFont()
        // "AB AB AB": word width 1100 (600 - 100 kern + 500? no kern across
        // space) -> with bounds 2600 wide two words fit per line.
        let text = try Self.makeEditText(
            text: "AB AB AB",
            bounds: SWFRect(xMin: 0, xMax: 2600, yMin: 0, yMax: 4000),
            wordWrap: true
        )
        let layout = SWFTextLayout.editText(text, font: font)
        let run = try #require(layout.runs.first)
        let baselines = Set(run.glyphs.map(\.y))
        #expect(baselines.count == 2)
        // The wrapped word restarts at the left edge.
        let secondLineY = baselines.max() ?? 0
        let secondLineXs = run.glyphs.filter { $0.y == secondLineY }.map(\.x)
        #expect(secondLineXs.first == 40)
    }

    @Test func centerAlignmentCentersTheLine() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(
            text: "A",
            bounds: SWFRect(xMin: 0, xMax: 2000, yMin: 0, yMax: 2000),
            align: 2
        )
        let layout = SWFTextLayout.editText(text, font: font)
        let run = try #require(layout.runs.first)
        // Line width 600 in 1920 between the gutters -> starts at 40 + 660.
        #expect(run.glyphs.first?.x == 700)
    }

    @Test func rightAlignmentFlushesTheLineRight() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(
            text: "A",
            bounds: SWFRect(xMin: 0, xMax: 2000, yMin: 0, yMax: 2000),
            align: 1
        )
        let layout = SWFTextLayout.editText(text, font: font)
        let run = try #require(layout.runs.first)
        #expect(run.glyphs.first?.x == 1360)
    }

    @Test func missingGlyphsAreCountedAndSkipped() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(text: "AZB")
        let layout = SWFTextLayout.editText(text, font: font)
        #expect(layout.missingGlyphs == 1)
        #expect(layout.runs.first?.glyphs.count == 2)
    }

    @Test func emptyContentProducesNoRuns() throws {
        let font = try Self.makeFont()
        var builder = SWFEditTextBodyBuilder()
        builder.flags.hasFont = true
        builder.fontID = 1
        builder.fontHeight = 240
        let text = try SWFEditText.parse(tag: SWFTag(code: 37, body: builder.build()))
        let layout = SWFTextLayout.editText(text, font: font)
        #expect(layout.runs.isEmpty)
    }

    @Test func anHTMLFieldDrawsEachFontSpanAsARunAndAlignsItsParagraph() throws {
        let text = try Self.makeEditText(
            text: "<p align='right'><font color='#FF0000'>A</font>B</p>",
            bounds: SWFRect(xMin: 0, xMax: 2000, yMin: 0, yMax: 2000), html: true
        )
        let layout = try SWFTextLayout.editText(text, font: Self.makeFont())
        #expect(layout.runs.count == 2)
        #expect(layout.runs.first?.color == SWFColor(red: 255, green: 0, blue: 0, alpha: 255))
        #expect(layout.runs.first?.glyphs.first?.x == 860, "no kerning across two spans")
        #expect(layout.runs.last?.glyphs.first?.x == 1460)
    }

    @Test func aFontSizeAndLetterSpacingChangeTheAdvances() throws {
        let font = try Self.makeFont()
        let sized = try SWFTextLayout.editText(
            Self.makeEditText(text: "<font size='25.6'>A</font>B", html: true), font: font
        )
        #expect(sized.runs.first?.emTwips == 512)
        #expect(sized.runs.last?.glyphs.first?.x == 340)
        let spaced = try SWFTextLayout.editText(
            Self.makeEditText(text: "<font letterSpacing='1'>AB</font>", html: true), font: font
        )
        #expect(spaced.runs.first?.glyphs.last?.x == 660, "600 + 20 spacing")
    }

    @Test func kerningAppliesOnlyWhereTheTagTurnsItOn() throws {
        let font = try Self.makeFont()
        let html = "<font kerning='1'>AB</font><font kerning='0'>AB</font>"
        let layout = try SWFTextLayout.editText(
            Self.makeEditText(text: html, html: true), font: font
        )
        let places = layout.runs.flatMap(\.glyphs).map(\.x)
        #expect(places == [40, 540, 1040, 1640], "advances 600 and 500, and one pair of -100")
        let kept = try SWFTextLayout.editText(
            Self.makeEditText(
                text: "<font kerning='2'><font kerning='-1'>A<font kerning='x'>B</font></font>",
                html: true
            ), font: font
        )
        #expect(kept.runs.flatMap(\.glyphs).map(\.x) == [40, 540], "both keep the outer value")
    }

    @Test func eachParagraphIsALineAndAFaceDrawsInItsFont() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(
            text: "<p>A</p><p><font face='Other'>B</font></p>",
            html: true
        )
        #expect(text.plainText == "A\rB")
        let layout = SWFTextLayout.editText(text, font: font, fonts: {
            $0.face == "Other" ? SWFStyledFont(font: font) : nil
        })
        #expect(layout.lineCount == 2)
        #expect(layout.runs.last?.font?.font == font)
        let unresolved = SWFTextLayout.editText(text, font: font)
        #expect(unresolved.runs.allSatisfy { $0.font == nil })
    }

    @Test func aRuntimeTextTakesTheStylesTheCallerPasses() throws {
        let text = try Self.makeEditText(text: "AB")
        let styles = SWFTextStyles(spans: [
            SWFTextStyleSpan(start: 1, color: SWFColor(red: 0, green: 255, blue: 0, alpha: 255))
        ])
        let layout = try SWFTextLayout.editText(
            text,
            font: Self.makeFont(),
            content: "AB",
            styles: styles
        )
        #expect(layout.runs.count == 2)
        #expect(layout.runs.last?.color.green == 255)
    }
}

extension SWFTextLayoutTests {
    /// A negative indent, as a vanilla skill label stores, keeps the line in the field.
    @Test func aNegativeIndentStaysInsideTheField() throws {
        let font = try Self.makeFont()
        var builder = SWFEditTextBodyBuilder()
        builder.flags.hasLayout = true
        builder.layout = SWFEditTextLayout(
            align: 1, leftMargin: 0, rightMargin: 0, indent: -2, leading: 0
        )
        let parsed = try SWFEditText.parse(tag: SWFTag(code: 37, body: builder.build()))
        let text = try Self.makeEditText(
            text: "A",
            bounds: SWFRect(xMin: 0, xMax: 2000, yMin: 0, yMax: 2000),
            align: 1,
            indent: -2
        )
        let layout = SWFTextLayout.editText(text, font: font)

        #expect(parsed.layout?.indent == -2)
        #expect(layout.runs.first?.glyphs.first?.x == 1360)
    }
}

extension SWFTextLayoutTests {
    /// The line wraps at the space, which does not count for its place.
    @Test(arguments: [(UInt8(2), Float(700)), (1, 1360)])
    func theSpacesAtTheEndDoNotMoveALine(align: UInt8, start: Float) throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(
            text: "A  ",
            bounds: SWFRect(xMin: 0, xMax: 2000, yMin: 0, yMax: 2000),
            align: align
        )
        let layout = SWFTextLayout.editText(text, font: font)
        #expect(layout.runs.first?.glyphs.first?.x == start)
        #expect((layout.lines.first?.trailingSpace ?? 0) > 0)
    }

    /// A DefineFont2 with glyphs for "A" (advance 600), "B" (advance 500),
    /// and space (advance 300), layout ascent 800 / descent 200, and one
    /// kerning pair AB = -100 (all glyph units, EM 1024).
    private static func makeFont(leading: Int16 = 0) throws -> SWFFontDefinition {
        var builder = SWFFontBodyBuilder()
        builder.fontID = 1
        builder.flags.hasLayout = true
        builder.codes = [65, 66, 32]
        builder.shapes = [
            SWFFontBodyBuilder.triangleGlyphShape(size: 700),
            SWFFontBodyBuilder.triangleGlyphShape(size: 600),
            SWFFontBodyBuilder.glyphShape { _ in }
        ]
        builder.layout = SWFFontBodyBuilder.Layout(
            ascent: 800,
            descent: 200,
            leading: leading,
            advances: [600, 500, 300],
            bounds: [
                SWFRect(xMin: 0, xMax: 700, yMin: -700, yMax: 0),
                SWFRect(xMin: 0, xMax: 600, yMin: -600, yMax: 0),
                SWFRect(xMin: 0, xMax: 0, yMin: 0, yMax: 0)
            ],
            kerning: [SWFKerningRecord(code1: 65, code2: 66, adjustment: -100)]
        )
        return try SWFFontParser.parse(tag: SWFTag(code: 48, body: builder.build()))
    }
}

extension SWFTextLayoutTests {
    /// A picture taller than the font makes its line taller, and a positive `vspace` raises
    /// it by that many pixels, scaled by the shown height over the bitmap's.
    @Test func aTallPictureMakesATallLine() throws {
        let font = try Self.makeFont()
        let text = try Self.makeEditText(text: "")
        let image = SWFInlineImage(
            source: "L.png", width: 60, height: 100, verticalSpace: 3, bitmapHeight: 50
        )
        let layout = SWFTextLayout.editText(
            text, font: font, content: "\u{FFFC}A\nB", images: [image]
        )
        // Depth below the baseline: 2 x (1 - 3) px = -80 twips, so ascent 2080 and no descent
        // from the picture; the font's 200 descent stays.
        let first = try #require(layout.lines.first)
        #expect(first.ascent == 2080)
        #expect(first.height == 2280)
        #expect(layout.lines.last?.top == 2280)
        let glyphs = try #require(layout.runs.first).glyphs
        #expect(glyphs[0].y == 40 + 2080)
        #expect(layout.images.first?.y == Float(40 + 2080 - 80 - 2000))
        #expect(glyphs[1].y == 40 + 2280 + 800)
    }

    /// Without a layout block the line takes the font's leading; with one, the field's.
    @Test func theFieldLeadingReplacesTheFontLeading() throws {
        let font = try Self.makeFont(leading: 100)
        let plain = try Self.makeEditText(text: "A\nB")
        #expect(SWFTextLayout.editText(plain, font: font).lines.map(\.top) == [0, 1100])
        let laid = try Self.makeEditText(text: "A\nB", align: 0)
        #expect(SWFTextLayout.editText(laid, font: font).lines.map(\.top) == [0, 1000])
    }
}
