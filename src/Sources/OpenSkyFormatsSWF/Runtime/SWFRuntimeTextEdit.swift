// `TextField.getLineIndexAtPoint`, `replaceText`, and `length`, which the book movie uses
// to cut one page out of the whole text: it finds the first character of the lines at the
// page's top and bottom, then removes the text before and after them.
// See docs/engine/as2-display-runtime.md#text.

import Foundation

nonisolated extension SWFMovieRuntime {
    static func installTextFieldEditing(_ runtime: AS2Runtime, prototype: AS2Object) {
        AS2Runtime.method(runtime, on: prototype, name: "getLineIndexAtPoint") { context in
            guard
                let owner = SWFMovieRuntime.movieRuntime(context),
                let node = SWFMovieRuntime.node(context)
            else { return .integer(-1) }
            guard context.arguments.count >= 2 else { return .undefined }
            return try .integer(owner.lineIndex(atY: context.number(1), of: node))
        }
        AS2Runtime.method(runtime, on: prototype, name: "replaceText") { context in
            guard
                let owner = SWFMovieRuntime.movieRuntime(context),
                let node = SWFMovieRuntime.node(context)
            else { return .undefined }
            let begin = try context.number(0)
            let end = try context.number(1)
            guard begin.isFinite, end.isFinite, end >= 0, begin <= end else { return .undefined }
            try owner.replaceText(
                in: Int(begin) ..< Int(end), with: context.string(2), of: node
            )
            return .undefined
        }
    }

    /// The line under `y`, in pixels from the field's top, counting the scrolled-off lines;
    /// -1 when no line is there. Lines stack at the same advance `getCharBoundaries` uses.
    func lineIndex(atY y: Double, of node: SWFDisplayObject) -> Int {
        guard
            y.isFinite, y >= 0,
            let layout = measuredLayout(of: node, characters: false), layout.lineAdvance > 0
        else { return -1 }
        let firstLine = windowsLines(node) ? textScroll(of: node) - 1 : 0
        let line = firstLine + Int(Float(y) * Self.twipsPerPixel / layout.lineAdvance)
        return line < layout.lineStarts.count ? line : -1
    }

    /// The field's text length in UTF-16 units, as the movie counts it.
    func textLength(of node: SWFDisplayObject) -> Int? {
        guard textField(of: node) != nil else { return nil }
        return text(of: node)?.utf16.count ?? 0
    }

    /// Replaces `range`, in UTF-16 units, with `replacement`. A range that starts before the
    /// text changes nothing; one past its end appends the replacement. Styles, paragraph
    /// alignments, and inline pictures after the cut move with their text.
    func replaceText(in range: Range<Int>, with replacement: String, of node: SWFDisplayObject) {
        let current = Array((text(of: node) ?? "").utf16)
        guard range.lowerBound >= 0 else { return }
        if range.lowerBound > current.count, replacement.isEmpty {
            return
        }
        let begin = min(range.lowerBound, current.count)
        let cut = begin ..< min(max(begin, range.upperBound), current.count)
        let added = Array(replacement.utf16)
        let edit = TextEdit(removed: Array(current[cut]), added: added, at: cut.lowerBound)
        let images = edit.images(textImages(of: node), before: Array(current[..<cut.lowerBound]))
        let styles = edit.styles(
            textStyles(of: node),
            paragraph: Self.paragraphs(in: current[..<cut.lowerBound])
        )
        let result = Array(current[..<cut.lowerBound]) + added + Array(current[cut.upperBound...])
        setText(String(decoding: result, as: UTF16.self), of: node)
        node.textImages = images
        node.textStyles = styles
    }

    /// The paragraph breaks in `units`: each carriage return and each line feed.
    static func paragraphs(in units: ArraySlice<UInt16>) -> Int {
        units.count { $0 == 0x0A || $0 == 0x0D }
    }

    /// One `replaceText`, and how it moves what is keyed by place in the text.
    struct TextEdit {
        let removed: [UInt16]
        let added: [UInt16]
        let at: Int

        var shift: Int {
            added.count - removed.count
        }

        /// The pictures without those whose marker the edit removed.
        func images(_ images: [SWFInlineImage], before: [UInt16]) -> [SWFInlineImage] {
            let marker = SWFHTMLText.imageMarker.utf16.first
            let first = before.count { $0 == marker }
            let gone = removed.count { $0 == marker }
            guard gone > 0, first < images.count else { return images }
            var kept = images
            kept.removeSubrange(first ..< min(images.count, first + gone))
            return kept
        }

        /// Spans inside the cut start at the cut; spans after it move by the shift. The
        /// paragraphs after the cut renumber by the breaks it removed and added.
        func styles(_ styles: SWFTextStyles, paragraph: Int) -> SWFTextStyles {
            var spans: [SWFTextStyleSpan] = []
            for var span in styles.spans {
                if span.start >= at + removed.count {
                    span.start += shift
                } else if span.start > at {
                    span.start = at
                }
                if spans.last?.start == span.start {
                    spans.removeLast()
                }
                spans.append(span)
            }
            let breaks = SWFMovieRuntime.paragraphs(in: added[...])
                - SWFMovieRuntime.paragraphs(in: removed[...])
            let gone = SWFMovieRuntime.paragraphs(in: removed[...])
            var alignments: [Int: UInt8] = [:]
            for (index, align) in styles.alignments {
                if index <= paragraph {
                    alignments[index] = align
                } else if index > paragraph + gone {
                    alignments[index + breaks] = align
                }
            }
            return SWFTextStyles(spans: spans, alignments: alignments)
        }
    }
}
