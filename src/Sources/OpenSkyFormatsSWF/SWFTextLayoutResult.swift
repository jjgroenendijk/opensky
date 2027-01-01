// What laying out a text gives: its glyph runs, its lines, and its size, in twips.

import Foundation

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

    /// The widest line and the lines' height, in whole twips, without the gutters. The
    /// leading after the last line and an empty last line are not in the height.
    public var textWidth: Float = 0
    public var textHeight: Float = 0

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
    public var top: Float
    public var ascent: Float
    public var height: Float
    public var advance: Float
    /// Where the line starts, from the gutter, and its width with its trailing spaces.
    public var x: Float = 0
    public var width: Float = 0
    public var trailingSpace: Float = 0
    /// The DefineEditText code: 0 left, 1 right, 2 centre, 3 justify.
    public var align: UInt8 = 0

    /// A right-aligned or centred line, which is placed by its width.
    var isPlacedByWidth: Bool {
        align == 1 || align == 2
    }
}

/// One character's box in a laid-out field: its line, and its left edge and width in twips
/// from the start of its line.
nonisolated public struct SWFCharacterBox: Equatable, Sendable {
    public let character: Int
    public let line: Int
    public let x: Float
    public let width: Float
}
