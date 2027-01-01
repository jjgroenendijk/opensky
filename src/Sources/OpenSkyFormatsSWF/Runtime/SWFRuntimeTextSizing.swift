// The script side of a field's size: `autoSize`, `verticalAutoSize`, `verticalAlign`,
// `textAutoSize`, `wordWrap`, and `multiline`, and the box a field grows to.
// See docs/opensky/ui/as2-display-runtime.md#field-size.

import Foundation

/// What one text field's size follows. Two switches say whether the width and the height
/// grow with the text; `autoSize` reads only the mark that a script turned it on.
nonisolated struct SWFTextSizing: Equatable {
    enum Side: String { case left, right, center }

    private(set) var isOn = false
    private(set) var side = Side.left
    private(set) var growsWidth: Bool
    private(set) var growsHeight: Bool
    var placing = SWFTextPlacing()
    private(set) var wordWrap: Bool
    private(set) var multiline: Bool

    /// The field's `AutoSize` flag sizes it until a script changes that.
    init(flags: SWFEditTextFlags) {
        wordWrap = flags.wordWrap
        multiline = flags.multiline
        growsWidth = flags.autoSize && !(flags.wordWrap && flags.multiline)
        growsHeight = flags.autoSize
    }

    var grows: Bool {
        growsWidth || growsHeight
    }

    /// An unknown word turns the sizing on and keeps the side.
    mutating func setAutoSize(_ value: AS2Value) {
        switch value {
        case .boolean(false), .string("none"):
            setOn(false)
            return
        case .boolean(true): side = .left
        case let .string(name): side = Side(rawValue: name) ?? side
        default: break
        }
        setOn(true)
    }

    private mutating func setOn(_ isOn: Bool) {
        guard isOn != self.isOn else { return }
        self.isOn = isOn
        followMark()
    }

    private mutating func followMark() {
        growsWidth = isOn && !wordWrap
        growsHeight = isOn
    }

    /// `none` stops the growing height; an unknown word starts it and keeps the edge.
    mutating func setVerticalAutoSize(_ name: String) {
        placing.edge = SWFTextEdge(rawValue: name) ?? placing.edge
        growsHeight = name != SWFTextEdge.none.rawValue
    }

    mutating func setWordWrap(_ wraps: Bool) {
        guard wraps != wordWrap else { return }
        wordWrap = wraps
        followMark()
    }

    mutating func setMultiline(_ isMultiline: Bool) {
        guard isMultiline != multiline else { return }
        multiline = isMultiline
        followMark()
    }

    /// What a script reads under `name`, nil for another member.
    func member(_ name: String) -> AS2Value? {
        switch name {
        case "autoSize": .string(isOn ? side.rawValue : "none")
        case "verticalAutoSize":
            .string((growsHeight ? placing.edge : .none).rawValue)
        case "verticalAlign": .string(placing.edge.rawValue)
        case "textAutoSize": .string(placing.fit.rawValue)
        case "wordWrap": .boolean(wordWrap)
        case "multiline": .boolean(multiline)
        default: nil
        }
    }
}

/// What a field's last box was worked out from.
nonisolated struct SWFTextBoxInputs: Equatable {
    var text: String
    var html: String?
    var format: SWFTextFormat?
    var sizing: SWFTextSizing
    var bounds: SWFRect

    func isSameButForTheBox(_ other: SWFTextBoxInputs) -> Bool {
        var copy = self
        copy.bounds = other.bounds
        return copy == other
    }

    /// A new format or placing, with the same text and box.
    func onlyLooksDifferent(from other: SWFTextBoxInputs) -> Bool {
        text == other.text && html == other.html && bounds == other.bounds
    }
}

nonisolated extension SWFMovieRuntime {
    static let textSizingMembers: Set = [
        "autoSize", "verticalAutoSize", "verticalAlign", "textAutoSize", "wordWrap", "multiline"
    ]

    /// The size state of a text field, or nil for another node.
    func textSizing(of node: SWFDisplayObject) -> SWFTextSizing? {
        guard case let .editText(id) = node.content, let field = editText(id) else { return nil }
        return node.textSizing ?? SWFTextSizing(flags: field.flags)
    }

    func setTextSizing(_ name: String, of node: SWFDisplayObject, to value: AS2Value) -> Bool {
        guard
            Self.textSizingMembers.contains(name), var sizing = textSizing(of: node)
        else { return false }
        switch name {
        case "autoSize": sizing.setAutoSize(value)
        case "verticalAutoSize": sizing.setVerticalAutoSize(runtime.coercion.toString(value))
        case "verticalAlign":
            let edge = SWFTextEdge(rawValue: runtime.coercion.toString(value))
            sizing.placing.edge = edge ?? sizing.placing.edge
        case "textAutoSize":
            let fit = SWFTextPlacing.Fit(rawValue: runtime.coercion.toString(value))
            sizing.placing.fit = fit ?? sizing.placing.fit
        case "wordWrap": sizing.setWordWrap(runtime.coercion.toBoolean(value))
        default: sizing.setMultiline(runtime.coercion.toBoolean(value))
        }
        node.textSizing = sizing
        if name != "verticalAlign", name != "textAutoSize" {
            node.textCorner.isStale = true
        }
        markDirty()
        return true
    }

    /// Where a field's top left corner is, in parent twips: what `_x` and `_y` read.
    func textCorner(of node: SWFDisplayObject) -> SIMD2<Float>? {
        guard let bounds = textField(of: node)?.bounds else { return nil }
        let corner = node.textCorner.reported ?? SIMD2(Float(bounds.xMin), Float(bounds.yMin))
        return SWFTransform(matrix: node.matrix).apply(corner)
    }
}

/// The corner `_x` and `_y` report. A new format alone resizes the field and leaves the
/// old corner here until the next change that refreshes it.
nonisolated struct SWFTextCorner {
    var reported: SIMD2<Float>?
    var isStale = false
}

extension SWFMovieRuntime {
    /// Grows a field's box to its text.
    nonisolated struct TextBoxGrowth {
        let owner: SWFMovieRuntime

        /// Sets `field.bounds` to the grown box. Works only after a change of what it reads.
        func grow(_ field: inout SWFEditText, sizing: SWFTextSizing, node: SWFDisplayObject) {
            let inputs = SWFTextBoxInputs(
                text: owner.text(of: node) ?? "", html: node.textHTML, format: node.textFormat,
                sizing: sizing, bounds: field.bounds
            )
            let previous = node.textBoxInputs
            let refreshes = node.textCorner.isStale
            if refreshes {
                node.textCorner = SWFTextCorner()
            }
            guard inputs != previous, let layout = layout(of: field, inputs: inputs, node: node)
            else { return }
            let onlyBox = previous.map(inputs.isSameButForTheBox) ?? false
            let box = grown(
                field.bounds,
                to: layout,
                sizing: sizing,
                keeping: onlyBox ? previous : nil
            )
            if let previous, !refreshes, inputs.onlyLooksDifferent(from: previous) {
                keepCorner(of: node, from: field.bounds, to: box)
            } else {
                node.textCorner = SWFTextCorner()
            }
            node.textBoxInputs = inputs
            node.textBoxInputs?.bounds = box
            node.textBounds = box
            field.bounds = box
        }

        private func layout(
            of field: SWFEditText, inputs: SWFTextBoxInputs, node: SWFDisplayObject
        ) -> SWFTextLayoutResult? {
            let scene = owner.movieScene
            guard let font = scene.resolvedFont(for: field) else { return nil }
            var natural = field
            natural.placing = SWFTextPlacing()
            return SWFTextLayout.editText(
                natural, font: font, content: inputs.text, images: owner.textImages(of: node),
                styles: owner.textStyles(of: node), fonts: scene.spanFont(for: field)
            )
        }

        /// The box around the text and its gutters. `previous` is set when a script only
        /// wrote the size: a larger box then stays, unless an edge or the middle holds it.
        private func grown(
            _ box: SWFRect, to layout: SWFTextLayoutResult, sizing: SWFTextSizing,
            keeping previous: SWFTextBoxInputs?
        ) -> SWFRect {
            let width = Int32(layout.textWidth + 2 * SWFTextLayout.gutter)
            let height = Int32(layout.textHeight + 2 * SWFTextLayout.gutter)
            var (left, right) = (box.xMin, box.xMax)
            var (top, bottom) = (box.yMin, box.yMax)
            let keepsWidth = previous != nil && sizing.side == .left && right - left > width
                && layout.lines.allSatisfy { $0.align == 0 }
            if sizing.growsWidth, !keepsWidth {
                switch sizing.side {
                case .left: right = left + width
                case .right: left = right - width
                case .center:
                    left += (right - left - width) / 2
                    right = left + width
                }
            }
            let rewraps = sizing.wordWrap
                && previous.map { $0.bounds.xMax - $0.bounds.xMin } != right - left
            let keepsHeight = previous != nil && !rewraps && bottom - top > height
                && [.none, .top].contains(sizing.placing.edge)
            if sizing.growsHeight, !keepsHeight {
                switch sizing.placing.edge {
                case .none, .top: bottom = top + height
                case .bottom: top = bottom - height
                case .center:
                    top += (bottom - top - height) / 2
                    bottom = top + height
                }
            }
            return SWFRect(xMin: left, xMax: right, yMin: top, yMax: bottom)
        }

        private func keepCorner(
            of node: SWFDisplayObject, from old: SWFRect, to new: SWFRect
        ) {
            if (old.xMin, old.yMin) != (new.xMin, new.yMin), node.textCorner.reported == nil {
                node.textCorner.reported = SIMD2(Float(old.xMin), Float(old.yMin))
            }
        }
    }
}
