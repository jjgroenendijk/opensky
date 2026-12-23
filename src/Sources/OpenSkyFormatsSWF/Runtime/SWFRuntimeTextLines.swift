// `TextField.getLineOffset`, `getCharBoundaries`, and `getLineMetrics`, which a movie uses
// to place a clip next to its text: the journal places its objectives under the quest
// description, and its bottom bar buttons after their labels. All read the field's layout.
// See docs/skyrim/ui/as2-display-runtime.md#text.

import Foundation

nonisolated extension SWFMovieRuntime {
    static func installTextFieldLines(_ runtime: AS2Runtime, prototype: AS2Object) {
        TextLineNatives.installTextFieldLines(runtime, prototype: prototype)
    }

    static func installTextFieldLineMetrics(_ runtime: AS2Runtime, prototype: AS2Object) {
        TextLineNatives.installTextFieldLineMetrics(runtime, prototype: prototype)
    }

    /// The field's text laid out from its first line, or nil when its font does not resolve.
    func measuredLayout(of node: SWFDisplayObject, characters: Bool) -> SWFTextLayoutResult? {
        TextLineNatives(owner: self).measuredLayout(of: node, characters: characters)
    }
}

extension SWFMovieRuntime {
    /// Installs the line methods of a text field and measures its layout.
    nonisolated struct TextLineNatives {
        let owner: SWFMovieRuntime
        static func installTextFieldLines(_ runtime: AS2Runtime, prototype: AS2Object) {
            AS2Runtime.method(runtime, on: prototype, name: "getLineOffset") { context in
                guard
                    let owner = SWFMovieRuntime.movieRuntime(context),
                    let node = SWFMovieRuntime.node(context),
                    let layout = owner.measuredLayout(of: node, characters: false)
                else { return .integer(-1) }
                let line = try context.number(0)
                guard line.isFinite, line >= 0, Int(line) < layout.lineStarts.count else {
                    return .integer(-1)
                }
                return .integer(layout.lineStarts[Int(line)])
            }
            AS2Runtime.method(runtime, on: prototype, name: "getCharBoundaries") { context in
                guard
                    let owner = SWFMovieRuntime.movieRuntime(context),
                    let node = SWFMovieRuntime.node(context),
                    let layout = owner.measuredLayout(of: node, characters: true),
                    !context.arguments.isEmpty else { return .undefined }
                let character = try context.number(0)
                // A line break has no box, so the first index of an empty line is null too.
                guard
                    character.isFinite,
                    let box = layout.characterBoxes.first(where: { $0.character == Int(character) })
                else { return .null }
                let line = layout.lines[box.line]
                let top = line.top + SWFTextLayout.gutter
                let frame = RectangleBox(
                    x: Double(box.x / 20), y: Double(top / 20),
                    width: Double(box.width / 20), height: Double(line.height / 20)
                )
                return SWFMovieRuntime.makeRectangle(context.runtime, frame)
            }
            SWFMovieRuntime.installTextFieldLineMetrics(runtime, prototype: prototype)
        }

        static func installTextFieldLineMetrics(_ runtime: AS2Runtime, prototype: AS2Object) {
            AS2Runtime.method(runtime, on: prototype, name: "getLineMetrics") { context in
                guard
                    let owner = SWFMovieRuntime.movieRuntime(context),
                    let node = SWFMovieRuntime.node(context),
                    let layout = owner.measuredLayout(of: node, characters: true)
                else { return .undefined }
                let line = try context.number(0)
                guard line.isFinite, line >= 0, layout.lines.indices.contains(Int(line)) else {
                    return .undefined
                }
                let metricsOfLine = layout.lines[Int(line)]
                let boxes = layout.characterBoxes.filter { $0.line == Int(line) }
                let left = boxes.map(\.x).min() ?? 0
                let right = boxes.map { $0.x + $0.width }.max() ?? left
                let metrics = context.runtime.makeObject()
                let values: [(String, Float)] = [
                    ("x", left), ("width", right - left), ("height", metricsOfLine.advance),
                    ("ascent", metricsOfLine.ascent),
                    ("descent", metricsOfLine.height - metricsOfLine.ascent),
                    ("leading", metricsOfLine.advance - metricsOfLine.height)
                ]
                for (name, twips) in values {
                    metrics.assign(.number(Double(twips / 20)), for: name)
                }
                return .object(metrics)
            }
        }

        func measuredLayout(of node: SWFDisplayObject, characters: Bool) -> SWFTextLayoutResult? {
            let movieScene = owner.movieScene
            guard
                let field = owner.textField(of: node),
                let font = movieScene.resolvedFont(for: field)
            else {
                return nil
            }
            return SWFTextLayout.editText(
                field, font: font, content: owner.text(of: node) ?? "",
                images: owner.textImages(of: node),
                styles: owner.textStyles(of: node), fonts: movieScene.spanFont(for: field),
                measuresCharacters: characters
            )
        }
    }
}
