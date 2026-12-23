// Which picture a glyph of a movie's text is drawn from.
// See docs/skyrim/formats/swf-text.md.

import OpenSkyFormatsSWF
import OpenSkyRenderCore
import simd

nonisolated extension SWFMovieResources.PlannedTextRun {
    /// A glyph's atlas picture and the shape its quad still needs. A high glyph that is
    /// turned, slanted, or stretched is drawn at its own shape while the atlas has room.
    func picture(
        ofGlyph glyphIndex: Int, emPixels: Int, shape: SWFTransform, in atlas: UIGlyphAtlas
    ) -> (entry: UIGlyphEntry, shape: SWFTransform) {
        let draw = { (shape: SWFTransform?, widening: Float) in
            atlas.swfEntry(
                fontKey: fontKey, glyphIndex: glyphIndex, emPixelSize: emPixels,
                look: (shape?.packedLinear ?? .zero, widening)
            ) {
                SWFGlyphPath.makePath(
                    segments: font.glyphs[glyphIndex].segments, unitsPerEM: font.unitsPerEM,
                    emPixelSize: emPixels, slant: made.isItalic ? SWFFontStyle.madeSlant : 0,
                    shape: shape ?? .identity
                )
            }
        }
        let widening = made.isBold ? SWFFontStyle.madeWidening * Float(emPixels) : 0
        let upright = draw(nil, widening)
        let height = upright.size.y - 2 * Float(UIGlyphAtlas.padding)
        guard
            !SWFTextQuad.isUpright(shape), height >= SWFTextQuad.outlineHeight, widening == 0,
            clipBottom == nil, atlas.occupancy < 0.5
        else { return (upright, shape) }
        let shaped = draw(shape, 0)
        return shaped.isEmpty ? (upright, shape) : (shaped, .identity)
    }
}
