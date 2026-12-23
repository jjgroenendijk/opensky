// Twip-space glyph layout. DefineText uses its explicit pen offsets; edit text
// lays out from font metrics, with optional wrap and alignment. The output does
// not depend on the viewport. Advances are in glyph units, scaled by
// `textHeightTwips / unitsPerEM`. See docs/skyrim/formats/swf-text.md.

import Foundation

/// One glyph to draw: the glyph-table index plus the baseline pen position in
/// the text's local twip space.
nonisolated public struct SWFGlyphPlacement: Equatable, Sendable {
    public let glyphIndex: Int
    public let x: Float
    public let y: Float
}

/// A run of glyphs sharing one font, size, and color — one renderer draw.
nonisolated public struct SWFTextRun: Equatable, Sendable {
    /// Font id for static-text records (resolved against the movie's
    /// dictionary); nil for edit text, whose font the caller resolved already.
    public let fontID: UInt16?
    /// Text height (EM size) in twips.
    public let emTwips: Float
    /// Straight text color.
    public let color: SWFColor
    public let glyphs: [SWFGlyphPlacement]
    /// The font of an HTML style, when the caller resolved one; nil is the field's font.
    public var font: SWFStyledFont?
}

nonisolated public struct SWFTextLayoutResult: Equatable, Sendable {
    public let runs: [SWFTextRun]
    /// Characters with no glyph in the font (skipped, never fatal).
    public let missingGlyphs: Int
    /// Lines after wrapping, and how many of them fit the field from the first shown one.
    public var lineCount = 0
    public var visibleLineCount = 0
    /// Set when a line shows only in part: the field's bottom edge, in text-local twips,
    /// where the renderer cuts the glyphs.
    public var clipBottom: Float?
    /// The `<img>` pictures of an HTML field, placed in their lines.
    public var images: [SWFInlineImagePlacement] = []
    /// Every line, from the first, scrolled off or not.
    public var lines: [SWFTextLine] = []
    /// Each drawn character's box, from the first line, when the caller asked for them.
    public var characterBoxes: [SWFCharacterBox] = []

    /// Every line's first character index, in UTF-16 units.
    public var lineStarts: [Int] {
        lines.map(\.start)
    }

    /// The line `offset` twips below the top of line `first`, nil past the last line.
    public func line(atOffset offset: Float, from first: Int) -> Int? {
        guard lines.indices.contains(first), offset >= 0 else { return nil }
        let target = lines[first].top + offset
        guard let last = lines.last, target < last.top + last.advance else { return nil }
        return lines[first...].lastIndex { $0.top <= target }
    }
}

/// One laid-out line, in twips. `top` counts from the first line's top. The height is the
/// line's largest ascent plus its largest descent; the advance adds the leading.
nonisolated public struct SWFTextLine: Equatable, Sendable {
    public let start: Int
    public let top: Float
    public let ascent: Float
    public let height: Float
    public let advance: Float
}

/// One character's box in a laid-out field: its line, and its left edge and width in twips
/// from the field's left edge.
nonisolated public struct SWFCharacterBox: Equatable, Sendable {
    public let character: Int
    public let line: Int
    public let x: Float
    public let width: Float
}

nonisolated public enum SWFTextLayout: Sendable {
    /// The glyphs of one style span, nil for the field's own style.
    private typealias SpanGlyphs = (span: Int?, glyphs: [SWFGlyphPlacement])

    static let twipsPerPixel: Float = 20

    /// Lays out a DefineText/DefineText2 block. Record state (font, height,
    /// color, pen offsets) inherits from earlier records; glyph advances move
    /// the pen. Positions are in the text tag's local space (its MATRIX is
    /// applied by the scene, not here).
    public static func staticText(_ text: SWFTextDefinition) -> SWFTextLayoutResult {
        var runs: [SWFTextRun] = []
        var fontID: UInt16?
        var emTwips: Float = 240
        var color = SWFColor(red: 0, green: 0, blue: 0, alpha: 255)
        var penX: Float = 0
        var penY: Float = 0
        for record in text.records {
            if let recordFont = record.fontID {
                fontID = recordFont
            }
            if let height = record.textHeight {
                emTwips = Float(height)
            }
            if let recordColor = record.color {
                color = recordColor
            }
            if let xOffset = record.xOffset {
                penX = Float(xOffset)
            }
            if let yOffset = record.yOffset {
                penY = Float(yOffset)
            }
            var glyphs: [SWFGlyphPlacement] = []
            glyphs.reserveCapacity(record.glyphs.count)
            for entry in record.glyphs {
                glyphs.append(SWFGlyphPlacement(glyphIndex: entry.glyphIndex, x: penX, y: penY))
                penX += Float(entry.advance)
            }
            if !glyphs.isEmpty {
                runs.append(SWFTextRun(
                    fontID: fontID, emTwips: emTwips, color: color, glyphs: glyphs
                ))
            }
        }
        return SWFTextLayoutResult(runs: runs, missingGlyphs: 0)
    }

    /// Lays out an edit text with the resolved font. A non-nil `content`
    /// replaces `InitialText`, for text set by ActionScript. Alignment comes
    /// from the layout block; justify falls back to left. A non-nil `firstLine`
    /// draws from that zero-based line and only the lines that fit the bounds.
    public static func editText(
        _ text: SWFEditText,
        font: SWFFontDefinition,
        content override: String? = nil,
        firstLine: Int? = nil,
        images: [SWFInlineImage] = [],
        styles: SWFTextStyles = .none,
        fonts: (SWFTextStyleSpan) -> SWFStyledFont? = { _ in nil },
        measuresCharacters: Bool = false
    ) -> SWFTextLayoutResult {
        let content = override ?? text.plainText
        guard let content, !content.isEmpty, !font.glyphs.isEmpty else {
            return SWFTextLayoutResult(runs: [], missingGlyphs: 0)
        }
        let authored = override == nil ? text.htmlContent : nil
        let styles = authored?.styles ?? styles
        let images = authored?.images ?? images
        let metrics = FontScaledMetrics(
            font: font, emTwips: Float(text.fontHeight ?? 240)
        )
        let faces = styles.spans.map(fonts)
        let spanMetrics = zip(styles.spans, faces).map { span, face in
            FontScaledMetrics(font: face?.font ?? font, emTwips: span.sizeTwips ?? metrics.emTwips)
        }
        var shaper = LineShaper(
            metrics: metrics, images: images, styles: styles, spanMetrics: spanMetrics
        )
        let lines = shapeLines(content, text: text, shaper: &shaper)
        let boxes = measure(lines, text: text, shaper: shaper)
        var shown = lines.indices
        var drawn = lines.indices
        var clipBottom: Float?
        if let firstLine {
            let start = min(max(0, firstLine), max(0, lines.count - 1))
            let fitting = fittingLineCount(boxes, from: start, text: text)
            shown = start ..< min(lines.count, start + fitting)
            drawn = shown
            // Flash draws the next line too when its top is inside the field, cut by
            // the bottom edge. It does not count as a shown line for scrolling.
            if
                shown.endIndex < lines.count,
                textTop(text) + boxes[shown.endIndex].top - boxes[start].top
                < Float(text.bounds.yMax) - gutter
            {
                drawn = start ..< shown.endIndex + 1
                clipBottom = Float(text.bounds.yMax)
            }
        }
        let placed = place(
            lines: Array(zip(lines[drawn], boxes[drawn])), text: text, shaper: shaper
        )
        let color = text.color ?? SWFColor(red: 0, green: 0, blue: 0, alpha: 255)
        let runs = placed.glyphs.map { span, glyphs in
            SWFTextRun(
                fontID: nil, emTwips: span.map { spanMetrics[$0].emTwips } ?? metrics.emTwips,
                color: span.flatMap { styles.spans[$0].color } ?? color, glyphs: glyphs,
                font: span.flatMap { faces[$0] }
            )
        }
        var result = SWFTextLayoutResult(runs: runs, missingGlyphs: shaper.missingGlyphs)
        result.lineCount = lines.count
        result.visibleLineCount = shown.count
        result.clipBottom = clipBottom
        result.images = placed.images
        result.lines = boxes
        if measuresCharacters {
            result.characterBoxes = characterBoxes(lines: lines, text: text, styles: styles)
        }
        return result
    }

    /// One shaped line per paragraph, or more when the field wraps.
    private static func shapeLines(
        _ content: String, text: SWFEditText, shaper: inout LineShaper
    ) -> [ShapedLine] {
        let availableWidth = text.availableWidth
        var lines: [ShapedLine] = []
        for (index, paragraph) in paragraphs(in: content).enumerated() {
            var shaped = shaper.shape(paragraph.text, start: paragraph.start)
            shaped.paragraph = index
            if text.flags.wordWrap, availableWidth > 0 {
                lines.append(contentsOf: shaper.wrap(shaped, width: availableWidth))
            } else {
                lines.append(shaped)
            }
        }
        return lines
    }

    /// Each paragraph with its start in UTF-16 units. Every CR and every LF ends one, so a
    /// CR LF pair leaves an empty line between, as GFx lays out HTML text.
    static func paragraphs(in content: String) -> [(text: String, start: Int)] {
        let units = Array(content.utf16)
        var result: [(text: String, start: Int)] = []
        var start = 0
        var index = 0
        while index < units.count {
            let unit = units[index]
            guard unit == 0x0A || unit == 0x0D else {
                index += 1
                continue
            }
            result.append((String(decoding: units[start ..< index], as: UTF16.self), start))
            index += 1
            start = index
        }
        result.append((String(decoding: units[start...], as: UTF16.self), start))
        return result
    }

    /// The 2-pixel inset GFx keeps between the field's edge and its text.
    static let gutter: Float = 2 * twipsPerPixel

    /// The first line's top in text-local twips.
    private static func textTop(_ text: SWFEditText) -> Float {
        Float(text.bounds.yMin) + gutter
    }

    /// Whole lines from `start` that end inside the bounds, at least one. The scroll
    /// properties count these; a line the bottom edge cuts is drawn but not counted.
    private static func fittingLineCount(
        _ lines: [SWFTextLine], from start: Int, text: SWFEditText
    ) -> Int {
        let room = Float(text.bounds.yMax - text.bounds.yMin) - 2 * gutter
        guard lines.indices.contains(start) else { return 1 }
        let fitting = lines[start...].prefix { $0.top - lines[start].top + $0.height <= room }
        return max(1, fitting.count)
    }

    /// Where a line starts after the margins and the alignment. A paragraph's `<p align>`
    /// overrides the field's.
    private static func lineStartX(
        _ line: ShapedLine, text: SWFEditText, styles: SWFTextStyles
    ) -> Float {
        let availableWidth = text.availableWidth
        var startX = Float(text.bounds.xMin) + gutter + text.leftInset
        guard availableWidth > 0 else { return startX }
        switch styles.alignments[line.paragraph] ?? text.layout?.align ?? 0 {
        case 1: startX += availableWidth - line.width
        case 2: startX += (availableWidth - line.width) / 2
        default: break
        }
        return startX
    }

    private static func characterBoxes(
        lines: [ShapedLine],
        text: SWFEditText,
        styles: SWFTextStyles
    ) -> [SWFCharacterBox] {
        lines.enumerated().flatMap { index, line in
            let startX = lineStartX(line, text: text, styles: styles) - Float(text.bounds.xMin)
            return line.glyphs.map {
                SWFCharacterBox(
                    character: $0.character, line: index, x: startX + $0.x, width: $0.advance
                )
            }
        }
    }

    /// Positions shaped lines inside the field bounds: the first line's top sits one gutter
    /// below the field's top, and each baseline one line ascent below its line's top.
    /// Glyphs group by their style span, in the order each span first draws.
    private static func place(
        lines: [(ShapedLine, SWFTextLine)],
        text: SWFEditText,
        shaper: LineShaper
    ) -> (glyphs: [SpanGlyphs], images: [SWFInlineImagePlacement]) {
        let images = shaper.images, styles = shaper.styles
        var placed: [SpanGlyphs] = []
        var placedImages: [SWFInlineImagePlacement] = []
        let firstTop = lines.first?.1.top ?? 0
        for (line, box) in lines {
            let startX = lineStartX(line, text: text, styles: styles)
            let baseline = textTop(text) + box.top - firstTop + box.ascent
            for glyph in line.glyphs {
                if let index = glyph.imageIndex {
                    let image = images[index]
                    let top = baseline + image.depthBelowBaseline - image.height * twipsPerPixel
                    placedImages.append(SWFInlineImagePlacement(
                        image: image, x: startX + glyph.x, y: top
                    ))
                    continue
                }
                let placement = SWFGlyphPlacement(
                    glyphIndex: glyph.glyphIndex, x: startX + glyph.x, y: baseline
                )
                if let run = placed.firstIndex(where: { $0.span == glyph.span }) {
                    placed[run].glyphs.append(placement)
                } else {
                    placed.append((glyph.span, [placement]))
                }
            }
        }
        return (placed, placedImages)
    }
}

nonisolated extension SWFTextLayout {
    /// Each line's height from the largest ascent and descent of its glyphs and pictures.
    /// The field's `Leading` applies when the field has a layout block; without one the
    /// line takes the largest font leading of its glyphs.
    private static func measure(
        _ lines: [ShapedLine], text: SWFEditText, shaper: LineShaper
    ) -> [SWFTextLine] {
        var top: Float = 0
        return lines.map { line in
            var ascent: Float = 0, descent: Float = 0, fontLeading: Float = 0
            var measured = false
            for glyph in line.glyphs {
                measured = true
                if let index = glyph.imageIndex {
                    let image = shaper.images[index]
                    let depth = image.depthBelowBaseline
                    ascent = max(ascent, image.height * twipsPerPixel - depth)
                    descent = max(descent, depth)
                    continue
                }
                let metrics = glyph.span.map { shaper.spanMetrics[$0] } ?? shaper.metrics
                ascent = max(ascent, metrics.ascent)
                descent = max(descent, metrics.descent)
                fontLeading = max(fontLeading, metrics.leading)
            }
            if !measured {
                ascent = shaper.metrics.ascent
                descent = shaper.metrics.descent
                fontLeading = shaper.metrics.leading
            }
            let height = (ascent + descent).rounded()
            let leading = text.layout.map { Float($0.leading) } ?? fontLeading
            let box = SWFTextLine(
                start: line.start, top: top, ascent: ascent, height: height,
                advance: (height + leading).rounded()
            )
            top += box.advance
            return box
        }
    }
}

/// Vertical/horizontal font metrics scaled from glyph units to twips.
/// Fallback ratios (fractions of the EM square) apply when a font carries no
/// layout block; 96 of vanilla's 97 fonts have one, so they rarely do.
nonisolated private struct FontScaledMetrics {
    private static let fallbackAscentRatio: Float = 960 / 1024
    private static let fallbackDescentRatio: Float = 64 / 1024
    private static let fallbackAdvanceRatio: Float = 0.6

    let font: SWFFontDefinition
    let emTwips: Float
    let scale: Float
    let ascent: Float
    let descent: Float
    let leading: Float

    init(font: SWFFontDefinition, emTwips: Float) {
        self.font = font
        self.emTwips = emTwips
        scale = emTwips / Float(font.unitsPerEM)
        if let layout = font.layout, layout.ascent != 0 || layout.descent != 0 {
            ascent = Float(layout.ascent) * scale
            descent = Float(layout.descent) * scale
            leading = Float(layout.leading) * scale
        } else {
            ascent = emTwips * Self.fallbackAscentRatio
            descent = emTwips * Self.fallbackDescentRatio
            leading = Float(font.layout?.leading ?? 0) * scale
        }
    }

    func advance(ofGlyphAt index: Int) -> Float {
        if let layout = font.layout, index < layout.glyphMetrics.count {
            return Float(layout.glyphMetrics[index].advance) * scale
        }
        return emTwips * Self.fallbackAdvanceRatio
    }

    func kerning(_ first: UInt16, _ second: UInt16) -> Float {
        guard let layout = font.layout else { return 0 }
        let record = layout.kerning.first { $0.code1 == first && $0.code2 == second }
        return Float(record?.adjustment ?? 0) * scale
    }
}

/// One shaped glyph before line placement: pen x within its line plus its own
/// advance (kerning folded into the preceding glyph's effective advance).
nonisolated private struct ShapedGlyph {
    let glyphIndex: Int
    var x: Float
    let advance: Float
    /// Character is breakable whitespace (wrap point).
    let isSpace: Bool
    /// The character's index in the whole text, in UTF-16 units, as ActionScript counts.
    let character: Int
    /// The style span the glyph draws in, nil for the field's own style.
    var span: Int?

    /// An inline image stands in the line as a glyph with a negative index.
    var imageIndex: Int? {
        glyphIndex < 0 ? -1 - glyphIndex : nil
    }
}

nonisolated private struct ShapedLine {
    /// The index of the line's first character, even when the line has no glyph.
    var start: Int
    var paragraph = 0
    var glyphs: [ShapedGlyph] = []

    var width: Float {
        glyphs.last.map { $0.x + $0.advance } ?? 0
    }
}

/// Maps characters to glyph indices and accumulates pen advances. Kerning pairs apply only
/// where the HTML turned them on.
nonisolated private struct LineShaper {
    let metrics: FontScaledMetrics
    let images: [SWFInlineImage]
    let styles: SWFTextStyles
    /// The metrics of each style span, in span order.
    let spanMetrics: [FontScaledMetrics]
    private(set) var missingGlyphs = 0
    private(set) var nextImage = 0

    static let imageScalar = SWFHTMLText.imageMarker.unicodeScalars.first

    /// `start` is the paragraph's first character index in the whole text, in UTF-16 units.
    mutating func shape(_ text: String, start: Int = 0) -> ShapedLine {
        var line = ShapedLine(start: start)
        var penX: Float = 0
        var previousCode: UInt16?
        var previousSpan: Int?
        var character = start
        for scalar in text.unicodeScalars {
            defer { character += scalar.utf16.count }
            let span = styles.spans.isEmpty ? nil : styles.spanIndex(at: character)
            let metrics = span.map { spanMetrics[$0] } ?? metrics
            if span != previousSpan {
                previousCode = nil
                previousSpan = span
            }
            if scalar == Self.imageScalar, nextImage < images.count {
                // GFx moves the pen 2 pixels past a picture.
                let advance = (images[nextImage].width + 2) * SWFTextLayout.twipsPerPixel
                line.glyphs.append(ShapedGlyph(
                    glyphIndex: -1 - nextImage, x: penX, advance: advance, isSpace: false,
                    character: character, span: span
                ))
                nextImage += 1
                penX += advance
                previousCode = nil
                continue
            }
            guard scalar.value <= UInt16.max else {
                missingGlyphs += 1
                continue
            }
            let code = UInt16(scalar.value)
            guard let glyphIndex = metrics.font.glyphIndex(forCode: code) else {
                missingGlyphs += 1
                previousCode = nil
                continue
            }
            if let previous = previousCode, span.map({ styles.spans[$0].usesKerning }) == true {
                penX += metrics.kerning(previous, code)
            }
            let spacing = span.map { styles.spans[$0].letterSpacingTwips } ?? 0
            let advance = metrics.advance(ofGlyphAt: glyphIndex) + spacing
            line.glyphs.append(ShapedGlyph(
                glyphIndex: glyphIndex,
                x: penX,
                advance: advance,
                isSpace: scalar == " " || scalar == "\t",
                character: character,
                span: span
            ))
            penX += advance
            previousCode = code
        }
        return line
    }

    /// Greedy word wrap at breakable whitespace: whole words move to the next
    /// line (with the breaking spaces dropped); a single word wider than the
    /// field keeps its own overflowing line — no mid-word breaking.
    func wrap(_ line: ShapedLine, width: Float) -> [ShapedLine] {
        guard line.width > width, !line.glyphs.isEmpty else { return [line] }
        var lines: [ShapedLine] = []
        var current = ShapedLine(start: line.start, paragraph: line.paragraph)
        for word in words(of: line) {
            let wordWidth = word.last.map { $0.x - (word.first?.x ?? 0) + $0.advance } ?? 0
            if !current.glyphs.isEmpty, current.width + wordWidth > width {
                lines.append(current)
                current = ShapedLine(
                    start: word.first?.character ?? current.start, paragraph: line.paragraph
                )
            }
            let startX = current.width
            let wordStart = word.first?.x ?? 0
            for glyph in word {
                var moved = glyph
                moved.x = startX + glyph.x - wordStart
                current.glyphs.append(moved)
            }
        }
        lines.append(current)
        return lines
    }

    /// Splits a shaped line into words. Inter-word spaces attach to the end
    /// of the preceding word so intra-line spacing survives, while a break
    /// between words naturally drops them (word x-rebasing skips the gap).
    private func words(of line: ShapedLine) -> [[ShapedGlyph]] {
        var result: [[ShapedGlyph]] = []
        var current: [ShapedGlyph] = []
        var seenNonSpace = false
        for glyph in line.glyphs {
            if !glyph.isSpace, seenNonSpace, current.last?.isSpace == true {
                result.append(current)
                current = []
                seenNonSpace = false
            }
            current.append(glyph)
            seenNonSpace = seenNonSpace || !glyph.isSpace
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }
}

nonisolated extension SWFEditText {
    /// The left margin and the first-line indent, in twips.
    fileprivate var leftInset: Float {
        Float(layout.map { Int($0.leftMargin) + Int($0.indent) } ?? 0)
    }

    /// The width between the margins, where lines wrap and align.
    fileprivate var availableWidth: Float {
        Float(bounds.xMax - bounds.xMin) - 2 * SWFTextLayout.gutter - leftInset
            - Float(layout?.rightMargin ?? 0)
    }
}
