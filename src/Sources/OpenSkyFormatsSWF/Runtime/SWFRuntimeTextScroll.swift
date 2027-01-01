// `TextField.scroll`, `maxscroll`, and `bottomScroll`. A multiline field that wraps and
// does not grow with its text shows only the lines that fit its bounds, from `scroll` on.
// See docs/skyrim/ui/as2-display-runtime.md#text.

import Foundation

nonisolated extension SWFMovieRuntime {
    /// Whether the field shows a window of its lines. A field whose height grows with its
    /// text draws every line.
    func windowsLines(_ node: SWFDisplayObject) -> Bool {
        TextScrolling(owner: self).windowsLines(node)
    }

    /// `scroll`, clamped to `maxscroll` because the text may have shrunk since it was set.
    func textScroll(of node: SWFDisplayObject) -> Int {
        min(max(1, node.textScroll), maxScroll(of: node))
    }

    func scrollMember(_ name: String, of node: SWFDisplayObject) -> AS2Value? {
        guard textField(of: node) != nil else { return nil }
        switch name {
        case "length": return textLength(of: node).map { .integer($0) }
        case "textWidth", "textHeight":
            guard let layout = measuredLayout(of: node, characters: false) else { return nil }
            let twips = name == "textWidth" ? layout.textWidth : layout.textHeight
            return .integer(Int(twips / Self.twipsPerPixel))
        default: break
        }
        let scroll = textScroll(of: node)
        switch name {
        case "scroll":
            return .integer(scroll)
        case "maxscroll":
            return .integer(maxScroll(of: node))
        case "numLines":
            return .integer(max(1, measuredLayout(of: node, characters: false)?.lineCount ?? 1))
        default:
            let lines = textLines(of: node)
            let visible = lines.map { min($0.visible, $0.count - scroll + 1) } ?? 1
            return .integer(scroll + max(1, visible) - 1)
        }
    }

    func setTextScroll(_ value: AS2Value, of node: SWFDisplayObject) -> Bool {
        TextScrolling(owner: self).setTextScroll(value, of: node)
    }

    private func maxScroll(of node: SWFDisplayObject) -> Int {
        guard let lines = textLines(of: node) else { return 1 }
        return max(1, lines.count - lines.visible + 1)
    }

    private func textLines(of node: SWFDisplayObject) -> (count: Int, visible: Int)? {
        guard windowsLines(node), let field = textField(of: node) else { return nil }
        return movieScene.lineCounts(of: field, content: text(of: node) ?? "")
    }
}

nonisolated extension SWFMovieScene {
    /// How many lines `content` lays out to in `field`, and how many show at once.
    /// Nil when the field's font does not resolve.
    func lineCounts(of field: SWFEditText, content: String) -> (count: Int, visible: Int)? {
        guard let font = resolvedFont(for: field) else { return nil }
        let layout = SWFTextLayout.editText(
            field, font: font, content: content, firstLine: 0, fonts: spanFont(for: field)
        )
        return (layout.lineCount, layout.visibleLineCount)
    }
}

extension SWFMovieRuntime {
    /// Reads line wrapping and writes the scroll of a text field.
    nonisolated struct TextScrolling {
        let owner: SWFMovieRuntime

        func windowsLines(_ node: SWFDisplayObject) -> Bool {
            guard
                let field = owner.textField(of: node), field.flags.multiline, field.flags.wordWrap
            else {
                return false
            }
            return owner.textSizing(of: node)?.growsHeight == false
        }

        func setTextScroll(_ value: AS2Value, of node: SWFDisplayObject) -> Bool {
            let runtime = owner.runtime
            guard owner.textField(of: node) != nil else { return false }
            let number = runtime.coercion.toNumber(value)
            guard number.isFinite else { return true }
            let shown = owner.textScroll(of: node)
            node.textScroll = min(max(1, Int(number)), owner.maxScroll(of: node))
            owner.markDirty()
            if node.textScroll != shown {
                // CLIK's `ScrollBar` listens to its target field for `onScroller`.
                owner.broadcast("onScroller", from: node.object, arguments: [.object(node.object)])
            }
            return true
        }
    }
}
