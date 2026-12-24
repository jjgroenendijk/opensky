// The SWF layer's text draws: glyph quads from the shared atlas and the pictures inside an
// HTML field's lines, as vertices of the movie's glyph ring.

import OpenSkyFormatsSWF
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

nonisolated extension SWFFrameBuilder {
    /// Text draws: glyphs rasterize upright at the on-screen pixel size, and each quad's
    /// corners follow the transform's rotation and skew (`SWFTextQuad`).
    mutating func appendTextDraw(item: SWFSceneItem, clipCount: Int, commandIndex: Int) {
        guard let runs = movie.textPlans[commandIndex], !runs.isEmpty else { return }
        let textToPixels = stageToPixels.concatenating(item.transform)
        let pixelsPerTwip = SWFTextQuad.heightScale(of: textToPixels)
        guard pixelsPerTwip > 0 else {
            skipped += 1
            return
        }
        for run in runs {
            guard uniforms.count < movie.drawCapacity else {
                skipped += 1
                continue
            }
            let quadStart = glyphVertices.count / 6
            let emPixels = max(1, min(1024, Int((run.emTwips * pixelsPerTwip).rounded())))
            appendGlyphQuads(run: run, emPixels: emPixels, textToPixels: textToPixels)
            let quadCount = glyphVertices.count / 6 - quadStart
            if quadCount > 0 {
                uniforms.append(.draw(makeUniforms(
                    transform: pixelsToClip,
                    fill: .solid(run.color),
                    colorTransform: item.colorTransform,
                    fillMode: .glyph
                )))
                append(SWFDrawOp(
                    kind: .content(clipCount: clipCount, blend: item.blend),
                    usesGlyphBuffer: true,
                    vertexStart: quadStart * 6,
                    vertexCount: quadCount * 6,
                    uniformIndex: uniforms.count - 1,
                    bitmapId: nil,
                    glyphCount: quadCount
                ))
            }
            appendInlineImages(run, item: item, clipCount: clipCount, textToPixels: textToPixels)
        }
    }

    /// An HTML field's `<img>` pictures: one bitmap quad each in the glyph ring, cut at the
    /// field's bottom edge like the glyphs.
    private mutating func appendInlineImages(
        _ run: SWFMovieResources.PlannedTextRun,
        item: SWFSceneItem,
        clipCount: Int,
        textToPixels: SWFTransform
    ) {
        let twipsPerPixel: Float = 20
        let scale = SWFTextQuad.heightScale(of: textToPixels)
        let shape = SWFTextQuad.shape(of: textToPixels)
        for placement in run.inlineImages {
            guard
                let id = movie.scene.movie.exportedNames[placement.image.source],
                movie.bitmaps[id] != nil,
                uniforms.count < movie.drawCapacity,
                glyphVertices.count / 6 < movie.glyphQuadCapacity
            else {
                skipped += 1
                continue
            }
            let anchor = SIMD2(placement.x, placement.y)
            let origin = textToPixels.apply(anchor)
            let size = SIMD2(placement.image.width, placement.image.height) * twipsPerPixel * scale
            guard size.x > 0, size.y > 0 else { continue }
            let bottom = run.clipBottom.map { ($0 - anchor.y) * scale }
            // The shader reads the bitmap at the pixel position mapped to 0...1 of the picture.
            guard
                let quad = SWFTextQuad(
                    origin: origin, shape: shape, localMin: .zero, localMax: size,
                    localBottom: bottom, uvMin: .zero, uvMax: .one
                ),
                let toUV = SWFTextQuad.pixelsToUnit(
                    origin: origin, shape: shape, localMin: .zero, localSize: size
                )
            else { continue }
            let quadStart = glyphVertices.count / 6
            appendGlyphQuad(quad.vertices)
            uniforms.append(.draw(makeUniforms(
                transform: pixelsToClip,
                fill: .bitmap(characterId: id, toUV: toUV, tiled: false),
                colorTransform: item.colorTransform
            )))
            append(SWFDrawOp(
                kind: .content(clipCount: clipCount, blend: item.blend),
                usesGlyphBuffer: true,
                vertexStart: quadStart * 6,
                vertexCount: 6,
                uniformIndex: uniforms.count - 1,
                bitmapId: id,
                glyphCount: 0
            ))
        }
    }

    private mutating func appendGlyphQuads(
        run: SWFMovieResources.PlannedTextRun,
        emPixels: Int,
        textToPixels: SWFTransform
    ) {
        let font = run.font
        let scale = SWFTextQuad.heightScale(of: textToPixels)
        let textShape = SWFTextQuad.shape(of: textToPixels)
        for glyph in run.glyphs {
            guard
                glyphVertices.count / 6 < movie.glyphQuadCapacity,
                glyph.glyphIndex >= 0, glyph.glyphIndex < font.glyphs.count
            else {
                skipped += 1
                continue
            }
            let (entry, shape) = run.picture(
                ofGlyph: glyph.glyphIndex, emPixels: emPixels, shape: textShape, in: glyphAtlas
            )
            guard !entry.isEmpty else {
                // An outlined glyph with an empty atlas entry means the shared
                // atlas could not pack it (whitespace legitimately has none),
                // so it stays visible in the skipped tally instead of
                // disappearing quietly.
                if !font.glyphs[glyph.glyphIndex].segments.isEmpty {
                    skipped += 1
                }
                continue
            }
            let localMin = SIMD2(entry.bearing.x, -entry.bearing.y)
            // A line the field's bottom edge cuts shows only its top part, as in Flash.
            guard
                let quad = SWFTextQuad(
                    origin: textToPixels.apply(SIMD2(glyph.x, glyph.y)),
                    shape: shape,
                    localMin: localMin,
                    localMax: localMin + entry.size,
                    localBottom: run.clipBottom.map { ($0 - glyph.y) * scale },
                    uvMin: entry.uvMin,
                    uvMax: entry.uvMax
                )
            else { continue }
            appendGlyphQuad(quad.vertices)
        }
    }
}
