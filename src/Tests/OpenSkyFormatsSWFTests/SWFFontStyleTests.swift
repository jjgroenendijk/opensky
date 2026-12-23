// Which form of a font a text draws in: the style a `map` line forces, the style of
// `<b>` and `<i>`, and the plain form that stands in for a missing one.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFFontStyleTests {
    private static func fontTag(
        _ fontID: UInt16, name: String, bold: Bool = false, italic: Bool = false
    ) -> SWFFixture.Tag {
        var builder = SWFFontBodyBuilder.abFont(fontID: fontID)
        builder.name = name
        builder.flags.bold = bold
        builder.flags.italic = italic
        return SWFFixture.Tag(code: 48, body: builder.build())
    }

    /// `Both` has a plain and a bold form, and `Lone` only a plain one.
    private static func library() throws -> SWFFontLibrary {
        let fixture = SWFFixture(tags: [
            fontTag(1, name: "Both"), fontTag(2, name: "Both", bold: true),
            fontTag(3, name: "Lone")
        ])
        var library = SWFFontLibrary()
        try library.register(movie: "fonts.swf", file: SWFFile(data: fixture.build()))
        return library
    }

    private static func scene(html: String, map: String) throws -> SWFMovieScene {
        var field = SWFEditTextBodyBuilder()
        field.characterId = 5
        field.bounds = SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 2000)
        field.flags.hasText = true
        field.flags.html = true
        field.flags.hasFont = true
        field.fontID = 42
        field.fontHeight = 1024
        field.initialText = html
        var scene = try SWFMovieScene(movie: SWFDisplayFixture.movie(tags: [
            fontTag(42, name: "Own"),
            SWFFixture.Tag(code: 37, body: field.build()),
            SWFDisplayFixture.showFrameTag
        ]))
        try scene.resolveExternalFonts(config: .parse(map), library: library())
        return scene
    }

    private static func runs(html: String, map: String) throws -> [SWFTextRun] {
        let scene = try scene(html: html, map: map)
        let text = try #require(scene.movie.editText(5))
        let font = try #require(scene.resolvedFont(for: text))
        return SWFTextLayout.editText(text, font: font, fonts: scene.spanFont(for: text)).runs
    }

    @Test func aStyleWordForcesTheStyle() throws {
        let map = """
        map "$Bold" = "Both" Bold
        map "$Plain" = "Both" Normal
        map "$Free" = "Both" Demi
        """
        let html = "<font face='$Bold'>A</font><font face='$Plain'><b>A</b></font>"
            + "<font face='$Free'>A<b>B</b></font>"
        let fonts = try Self.runs(html: html, map: map).map(\.font)
        #expect(fonts.map { $0?.font.fontID } == [2, 1, 1, 2])
        #expect(fonts.allSatisfy { $0?.made == .plain })
        let config = SWFFontConfig.parse(map)
        #expect(try Self.library().resolve(alias: "$Bold", config: config)?.font.fontID == 2)
        #expect(config.maps.map(\.forcedStyle) == [SWFFontStyle(isBold: true), .plain, nil])
    }

    @Test func aMissingFormIsMadeFromThePlainOne() throws {
        let html = "A<b>B<i>A</i></b><font face='Lone'><i>B</i></font>"
        let runs = try Self.runs(html: html, map: "map \"Lone\" = \"Lone\"")
        #expect(runs.map { $0.font?.font.name } == [nil, "Own", "Own", "Lone"])
        #expect(runs.dropFirst().compactMap { $0.font?.made } == [
            SWFFontStyle(isBold: true), SWFFontStyle(isBold: true, isItalic: true),
            SWFFontStyle(isItalic: true)
        ])
        #expect(SWFStyledFont.pick(.plain, from: []) == nil)
        let forms = Set(runs.compactMap { $0.font?.form })
        #expect(forms.count == 3, "each made form has its own atlas key")
    }
}
