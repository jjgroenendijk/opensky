// The picture a text glyph is drawn from: upright for a small one, at its own shape for
// a high one, and widened for a made bold.

@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct PlannedTextRunGlyphTests {
    private static let stretched = SWFTransform(scaleX: 3, scaleY: 1)

    private static func run(
        made: SWFFontStyle = .plain, fontKey: Int = 1
    ) throws -> SWFMovieResources.PlannedTextRun {
        let font = try SWFFontParser.parse(tag: SWFTag(
            code: 48, body: SWFFontBodyBuilder.abFont(fontID: 1).build()
        ))
        return SWFMovieResources.PlannedTextRun(
            font: font, made: made, fontKey: fontKey, emTwips: 240, color: .one, glyphs: []
        )
    }

    @Test func aSmallGlyphStaysAnUprightPicture() throws {
        let atlas = UIGlyphAtlas()
        let small = try Self.run().picture(
            ofGlyph: 0, emPixels: 40, shape: Self.stretched, in: atlas
        )
        #expect(small.shape == Self.stretched)
        #expect(atlas.packedGlyphCount == 1)
    }

    @Test func aHighGlyphIsDrawnAtItsOwnShape() throws {
        let atlas = UIGlyphAtlas()
        let run = try Self.run()
        let upright = run.picture(ofGlyph: 0, emPixels: 200, shape: .identity, in: atlas)
        let shaped = run.picture(ofGlyph: 0, emPixels: 200, shape: Self.stretched, in: atlas)
        #expect(shaped.shape == .identity)
        #expect(shaped.entry.size.x > 2.8 * upright.entry.size.x)
        #expect(shaped.entry.size.y == upright.entry.size.y)
        var cut = run
        cut.clipBottom = 100
        let picture = cut.picture(ofGlyph: 0, emPixels: 200, shape: Self.stretched, in: atlas)
        #expect(picture.entry == upright.entry, "a cut line needs the upright picture")
    }

    @Test func aMadeBoldIsWider() throws {
        let atlas = UIGlyphAtlas()
        let plain = try Self.run().picture(ofGlyph: 0, emPixels: 100, shape: .identity, in: atlas)
        let bold = try Self.run(
            made: SWFFontStyle(isBold: true, isItalic: true), fontKey: 2
        )
        let entry = bold.picture(ofGlyph: 0, emPixels: 100, shape: .identity, in: atlas).entry
        #expect(entry.size.y == plain.entry.size.y)
        #expect(entry.size.x > plain.entry.size.x + 5)
    }
}
