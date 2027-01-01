// `TextField.scroll`, `maxscroll`, and `bottomScroll` over a synthetic font, and the
// first line the scene item hands the renderer.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFRuntimeTextScrollTests {
    /// "A" and "B" with ascent 800 and descent 200: a 1000-twip line at EM 1024.
    private static func fontTag() -> SWFFixture.Tag {
        var builder = SWFFontBodyBuilder()
        builder.fontID = 1
        builder.flags.hasLayout = true
        builder.codes = [65, 66]
        builder.shapes = [
            SWFFontBodyBuilder.triangleGlyphShape(size: 700),
            SWFFontBodyBuilder.triangleGlyphShape(size: 600)
        ]
        builder.layout = SWFFontBodyBuilder.Layout(
            ascent: 800, descent: 200, leading: 0, advances: [600, 500],
            bounds: [
                SWFRect(xMin: 0, xMax: 700, yMin: -700, yMax: 0),
                SWFRect(xMin: 0, xMax: 600, yMin: -600, yMax: 0)
            ],
            kerning: []
        )
        return SWFFixture.Tag(code: 48, body: builder.build())
    }

    /// Four lines in a field two lines high.
    private static func started() throws -> (SWFMovieRuntime, SWFDisplayObject) {
        var builder = SWFEditTextBodyBuilder()
        builder.characterId = 3
        // Two 1000-twip lines and the two 40-twip gutters.
        builder.bounds = SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 2080)
        builder.flags.hasText = true
        builder.flags.hasFont = true
        builder.flags.multiline = true
        builder.flags.wordWrap = true
        builder.fontID = 1
        builder.fontHeight = 1024
        builder.initialText = "A\nB\nA\nB"
        let runtime = try SWFRuntimeFixture.started(tags: [
            fontTag(),
            SWFFixture.Tag(code: 37, body: builder.build()),
            SWFRuntimeFixture.place(3, depth: 1, name: "field"),
            SWFDisplayFixture.showFrameTag
        ])
        return try (runtime, #require(runtime.root.child(named: "field")))
    }

    private func firstLine(_ runtime: SWFMovieRuntime) -> Int? {
        SWFRuntimeFixture.drawItems(runtime.makeScene()).first?.textFirstLine
    }

    @Test func maxscrollCountsTheLinesBelowTheField() throws {
        let (runtime, field) = try Self.started()
        #expect(runtime.member("scroll", of: field) == .number(1))
        #expect(runtime.member("maxscroll", of: field) == .number(3))
        #expect(runtime.member("bottomScroll", of: field) == .number(2))
        #expect(firstLine(runtime) == 0)
    }

    /// GFx `numLines` counts every laid-out line, shown or not.
    @Test func numLinesCountsEveryLine() throws {
        let (runtime, field) = try Self.started()
        #expect(runtime.member("numLines", of: field) == .number(4))
    }

    private static func call(
        _ name: String, _ argument: Double, on field: SWFDisplayObject, _ runtime: SWFMovieRuntime
    ) -> AS2Value {
        AS2Interpreter.invoke(
            in: runtime.runtime, field.object.lookup(name)?.property.value ?? .undefined,
            thisValue: .object(field.object), arguments: [.number(argument)]
        ).value
    }

    /// The journal puts its objectives under `getCharBoundaries(getLineOffset(last)).bottom`.
    @Test func theLastLinesBottomIsReadable() throws {
        let (runtime, field) = try Self.started()
        #expect(Self.call("getLineOffset", 3, on: field, runtime) == .integer(6))
        #expect(Self.call("getLineOffset", 9, on: field, runtime) == .integer(-1))
        let box = try #require(Self.call("getCharBoundaries", 6, on: field, runtime).objectValue)
        // The line top from line 0, plus the 2-pixel gutter; a line break has no box.
        #expect(box.lookup("y")?.property.value == .number(152))
        #expect(Self.call("getCharBoundaries", 1, on: field, runtime) == .null)
        #expect(box.lookup("width")?.property.value == .number(25))
        let getter = try #require(box.lookup("bottom")?.property.getter)
        let bottom = AS2Interpreter.invoke(
            in: runtime.runtime, .object(getter), thisValue: .object(box), arguments: []
        ).value
        #expect(bottom == .number(202))
        let metrics = try #require(Self.call("getLineMetrics", 0, on: field, runtime).objectValue)
        #expect(metrics.lookup("width")?.property.value == .number(30))
        #expect(metrics.lookup("ascent")?.property.value == .number(40))
    }

    @Test func scrollMovesTheDrawnWindowAndClamps() throws {
        let (runtime, field) = try Self.started()
        #expect(runtime.setMember("scroll", of: field, to: .number(2)))
        #expect(firstLine(runtime) == 1)
        #expect(runtime.member("bottomScroll", of: field) == .number(3))
        _ = runtime.setMember("scroll", of: field, to: .number(9))
        #expect(runtime.member("scroll", of: field) == .number(3))
        #expect(runtime.member("bottomScroll", of: field) == .number(4))
    }

    /// CLIK's `ScrollBar` follows its field through `onScroller`, once per real change.
    @Test func aScrollChangeTellsTheFieldsListeners() throws {
        let (runtime, field) = try Self.started()
        let listener = runtime.runtime.makeObject()
        AS2Runtime.method(runtime.runtime, on: listener, name: "onScroller") { context in
            context.thisObject?.assign(context.argument(0), for: "heard")
            return .undefined
        }
        let add = try #require(field.object.lookup("addListener")?.property.value)
        AS2Interpreter.invoke(
            in: runtime.runtime,
            add,
            thisValue: .object(field.object),
            arguments: [.object(listener)]
        )
        _ = runtime.setMember("scroll", of: field, to: .number(1))
        #expect(listener.lookup("heard") == nil)
        _ = runtime.setMember("scroll", of: field, to: .number(2))
        #expect(listener.lookup("heard")?.property.value == .object(field.object))
    }

    /// `shrink` fits the four lines into the field, so there is nothing to scroll.
    @Test func aShrunkTextHasNoLineToScrollTo() throws {
        let (runtime, field) = try Self.started()
        _ = runtime.setMember("textAutoSize", of: field, to: .string("shrink"))
        #expect(runtime.member("maxscroll", of: field) == .number(1))
        #expect(firstLine(runtime) == 0)
    }

    /// GFx `verticalAutoSize` grows the field to its lines; "none" keeps the window.
    @Test func aVerticallyAutoSizedFieldDrawsEveryLine() throws {
        let (runtime, field) = try Self.started()
        _ = runtime.setMember("verticalAutoSize", of: field, to: .string("none"))
        #expect(firstLine(runtime) != nil)
        _ = runtime.setMember("verticalAutoSize", of: field, to: .string("top"))
        #expect(firstLine(runtime) == nil)
    }

    /// The grown field reports its height: four 1000-twip lines and two 2-pixel gutters
    /// make 204 pixels, where the authored box is 104. A list stacks rows by this height.
    @Test func aVerticallyAutoSizedFieldReportsItsGrownHeight() throws {
        let (runtime, field) = try Self.started()
        #expect(runtime.displayProperty(.height, of: field) == .number(104))
        _ = runtime.setMember("verticalAutoSize", of: field, to: .string("top"))
        #expect(runtime.displayProperty(.height, of: field) == .number(204))
        #expect(runtime.displayProperty(.positionY, of: field) == .number(0))
    }

    private static func call(
        _ name: String, _ arguments: [AS2Value], on field: SWFDisplayObject,
        _ runtime: SWFMovieRuntime
    ) -> AS2Value {
        AS2Interpreter.invoke(
            in: runtime.runtime, field.object.lookup(name)?.property.value ?? .undefined,
            thisValue: .object(field.object), arguments: arguments
        ).value
    }

    /// Lines stack 50 pixels apart; below the last line there is none.
    @Test func theLineAtAPointCountsFromTheFieldsTop() throws {
        let (runtime, field) = try Self.started()
        #expect(Self.call("getLineIndexAtPoint", [.number(0), .number(60)], on: field, runtime)
            == .integer(1))
        #expect(Self.call("getLineIndexAtPoint", [.number(0), .number(160)], on: field, runtime)
            == .integer(3))
        #expect(Self.call("getLineIndexAtPoint", [.number(0), .number(250)], on: field, runtime)
            == .integer(-1))
    }

    /// The book movie's page cut: drop the text before line 1 and from line 3 on.
    @Test func replaceTextCutsOnePageOutOfTheText() throws {
        let (runtime, field) = try Self.started()
        #expect(runtime.member("length", of: field) == .integer(7))
        _ = Self.call("replaceText", [.number(0), .number(2), .string("")], on: field, runtime)
        _ = Self.call("replaceText", [.number(4), .number(5), .string("")], on: field, runtime)
        #expect(runtime.text(of: field) == "B\nA\n")
        _ = Self.call("replaceText", [.number(-1), .number(2), .string("")], on: field, runtime)
        _ = Self.call("replaceText", [.number(2), .number(1), .string("")], on: field, runtime)
        _ = Self.call("replaceText", [.number(9), .number(9), .string("")], on: field, runtime)
        #expect(runtime.text(of: field) == "B\nA\n")
        _ = Self.call("replaceText", [.number(9), .number(9), .string("B")], on: field, runtime)
        #expect(runtime.text(of: field) == "B\nA\nB")
    }

    /// Line starts count UTF-16 units, as `replaceText` does, and a CR LF pair is two
    /// breaks with an empty line between.
    @Test func everyCarriageReturnAndLineFeedEndsALine() {
        let paragraphs = SWFTextLayout.paragraphs(in: "AB\r\nB\rA\n")
        #expect(paragraphs.map(\.start) == [0, 3, 4, 6, 8])
        #expect(paragraphs.map(\.text) == ["AB", "", "B", "A", ""])
    }

    /// Styles and paragraph alignments after the cut move with their text.
    @Test func aCutMovesTheStylesAfterIt() {
        let edit = SWFMovieRuntime.TextEdit(removed: Array("A\nB".utf16), added: [], at: 0)
        let styles = SWFTextStyles(
            spans: [
                SWFTextStyleSpan(start: 0),
                SWFTextStyleSpan(start: 2),
                SWFTextStyleSpan(start: 5)
            ],
            alignments: [0: 1, 1: 2, 2: 3]
        )
        let moved = edit.styles(styles, paragraph: 0)
        #expect(moved.spans.map(\.start) == [0, 2])
        #expect(moved.alignments == [0: 1, 1: 3])
    }
}
