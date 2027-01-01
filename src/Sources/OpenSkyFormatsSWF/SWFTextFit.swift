// Fitting a text and its field to each other: the scale of GFx `textAutoSize`, the size a
// field grows to, and where the text stands in a field that is too tall.
// See docs/skyrim/formats/swf-text.md#fitting-text-and-field.

import Foundation
import simd

/// The vertical side that `verticalAlign` and `verticalAutoSize` share.
nonisolated public enum SWFTextEdge: String, Sendable {
    case none, top, center, bottom
}

/// How a script fits the text into its field.
nonisolated public struct SWFTextPlacing: Equatable, Sendable {
    /// `textAutoSize`: `shrink` only makes the text smaller, `fit` also larger.
    public enum Fit: String, Sendable { case none, shrink, fit }

    public var fit = Fit.none
    public var edge = SWFTextEdge.none

    /// The lowest line never gets lower than this, in twips.
    static let lowestLine: Float = 120

    /// One scale for the whole text, found in one step: the lines do not wrap again.
    func scale(text: SIMD2<Float>, inner: SIMD2<Float>, lowestLine: Float) -> Float {
        let room = simd_max(inner, .zero)
        let ratios: [Float] = switch fit {
        case .none: []
        case .shrink:
            [0, 1].filter { text[$0] > room[$0] }.map { room[$0] / text[$0] }
        case .fit:
            [0, 1].filter { text[$0] >= SWFTextLayout.twipsPerPixel }.map { room[$0] / text[$0] }
        }
        guard let scale = ratios.min(), scale != 1, lowestLine > 0 else { return 1 }
        return max(scale, Self.lowestLine / lowestLine)
    }
}

nonisolated extension SWFTextLayout {
    /// The drawn font size: 1/16 pixel steps, and whole pixels from 256 pixels up.
    static func scaledEm(_ twips: Float, by scale: Float) -> Float {
        guard scale != 1 else { return twips }
        let pixels = twips * scale / twipsPerPixel
        let steps: Float = pixels < 256 ? 16 : 1
        return (pixels * steps).rounded(.down) / steps * twipsPerPixel
    }
}

nonisolated extension SWFTextLine {
    /// How far the alignment moves the line in `room` twips. The spaces at its end do not count.
    func shift(in room: Float) -> Float {
        guard room > 0 else { return 0 }
        let visible = width - trailingSpace
        return switch align {
        case 1: room - visible
        case 2: (room - visible) / 2
        default: 0
        }
    }

    /// The same line scaled, each size cut down to a whole twip. A right-aligned or centred
    /// line is placed again in `room`, without its margins.
    func scaled(by scale: Float, in room: Float) -> SWFTextLine {
        func cut(_ twips: Float) -> Float {
            (twips * scale).rounded(.down)
        }
        var line = self
        line.top = cut(top)
        line.ascent = cut(ascent)
        line.height = cut(height)
        line.advance = line.height + cut(advance - height)
        line.width = cut(width)
        line.trailingSpace = cut(trailingSpace)
        line.x = isPlacedByWidth ? line.shift(in: room) : cut(x)
        return line
    }
}

nonisolated extension SWFEditText {
    /// The left margin and the first-line indent, in twips.
    var leftInset: Float {
        Float(layout.map { Int($0.leftMargin) + Int($0.indent) } ?? 0)
    }

    var rightMargin: Float {
        Float(layout?.rightMargin ?? 0)
    }

    /// The box without the gutter at each edge.
    var innerSize: SIMD2<Float> {
        SIMD2(Float(bounds.xMax - bounds.xMin), Float(bounds.yMax - bounds.yMin))
            - 2 * SWFTextLayout.gutter
    }

    /// The width between the margins, where lines wrap and align.
    var availableWidth: Float {
        innerSize.x - leftInset - rightMargin
    }

    /// Whether the player can type in the field.
    var isInput: Bool {
        !flags.readOnly
    }

    /// The text's width and height in whole twips, as a field grows to them.
    func size(of lines: [SWFTextLine], content: String, scale: Float) -> SIMD2<Float> {
        let inset = scale == 1 ? leftInset : (leftInset * scale).rounded(.down)
        let margin = scale == 1 ? rightMargin : (rightMargin * scale).rounded(.down)
        let width = lines.map { $0.width + inset + ($0.isPlacedByWidth ? margin : 0) }.max() ?? 0
        let endsEmpty = content.unicodeScalars.last.map { "\n\r".unicodeScalars.contains($0) }
        let counted = endsEmpty == true && !isInput ? lines.dropLast() : lines[...]
        let height = counted.last.map { $0.top + $0.height } ?? 0
        return SIMD2(width.rounded(.up), height.rounded(.up))
    }

    /// The `textAutoSize` scale of these unscaled lines.
    func fitScale(of lines: [SWFTextLine], content: String) -> Float {
        guard placing.fit != .none else { return 1 }
        return placing.scale(
            text: size(of: lines, content: content, scale: 1), inner: innerSize,
            lowestLine: lines.map(\.height).min() ?? 0
        )
    }

    /// How far below the inner top the text starts. A text that is too tall starts at the top.
    func verticalLead(textHeight: Float) -> Float {
        let room = innerSize.y - textHeight
        guard room > 0 else { return 0 }
        let centres = placing.edge == .none && placing.fit != .none && !flags.multiline
        return switch centres ? .center : placing.edge {
        case .none, .top: 0
        case .center: room / 2
        case .bottom: room
        }
    }
}
