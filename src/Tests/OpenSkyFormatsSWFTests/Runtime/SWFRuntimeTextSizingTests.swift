// The size a field takes from its text, and the scale a text takes from its field, over a
// synthetic font: "A" is 30 pixels wide, "B" 25, and a line 50 high.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFRuntimeTextSizingTests {
    private static func fontTag() -> SWFFixture.Tag {
        var builder = SWFFontBodyBuilder()
        builder.fontID = 1
        builder.flags.hasLayout = true
        builder.codes = [32, 65, 66]
        builder.shapes = [700, 700, 600].map { SWFFontBodyBuilder.triangleGlyphShape(size: $0) }
        builder.layout = SWFFontBodyBuilder.Layout(
            ascent: 800, descent: 200, leading: 0, advances: [200, 600, 500],
            bounds: Array(repeating: SWFRect(xMin: 0, xMax: 700, yMin: -700, yMax: 0), count: 3),
            kerning: []
        )
        return SWFFixture.Tag(code: 48, body: builder.build())
    }

    /// A field 200 by 100 pixels that the player cannot type in.
    private struct Field {
        let runtime: SWFMovieRuntime
        let node: SWFDisplayObject

        init(
            text: String = "AB", layout: SWFEditTextLayout? = nil,
            change: (inout SWFEditTextFlags) -> Void = { _ in }
        ) throws {
            var builder = SWFEditTextBodyBuilder()
            builder.characterId = 3
            builder.bounds = SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 2000)
            builder.flags.hasText = true
            builder.flags.hasFont = true
            builder.flags.readOnly = true
            builder.flags.hasLayout = layout != nil
            builder.layout = layout
            change(&builder.flags)
            builder.fontID = 1
            builder.fontHeight = 1024
            builder.initialText = text
            runtime = try SWFRuntimeFixture.started(tags: [
                fontTag(),
                SWFFixture.Tag(code: 37, body: builder.build()),
                SWFRuntimeFixture.place(3, depth: 1, name: "field"),
                SWFDisplayFixture.showFrameTag
            ])
            node = try #require(runtime.root.child(named: "field"))
        }

        subscript(_ name: String) -> AS2Value? {
            get { runtime.member(name, of: node) }
            nonmutating set {
                _ = runtime.setMember(name, of: node, to: newValue ?? .undefined)
            }
        }

        /// `_x`, `_y`, `_width`, and `_height`.
        var box: [Double] {
            ["_x", "_y", "_width", "_height"].map { name in
                guard case let .number(value)? = self[name] else { return .nan }
                return value
            }
        }

        var layout: SWFTextLayoutResult? {
            runtime.measuredLayout(of: node, characters: false)
        }
    }

    @Test(arguments: [
        ("left", 0.0), ("right", 141), ("center", 70.5)
    ])
    func autoSizeKeepsTheNamedSide(side: String, left: Double) throws {
        let field = try Field()
        field["autoSize"] = .string(side)
        #expect(field["autoSize"] == .string(side))
        #expect(field.box == [left, 0, 59, 54])
        #expect(field.runtime.localBounds(of: field.node).width == 59 * 20)
        let item = SWFRuntimeFixture.drawItems(field.runtime.makeScene()).first
        #expect(item?.textField?.bounds.xMax == Int32((left + 59) * 20))
    }

    @Test func autoSizeReadsAStringForEveryValue() throws {
        let field = try Field()
        #expect(field["autoSize"] == .string("none"))
        field["autoSize"] = .boolean(true)
        #expect(field["autoSize"] == .string("left"))
        field["autoSize"] = .string("right")
        field["autoSize"] = .string("Center")
        #expect(field["autoSize"] == .string("right"), "an unknown word keeps the side")
        field["autoSize"] = .boolean(false)
        #expect(field["autoSize"] == .string("none"))
    }

    /// The message box turns the sizing off, then takes a part off the grown height.
    @Test func switchedOffTheFieldKeepsItsGrownBox() throws {
        let field = try Field()
        field["autoSize"] = .string("center")
        #expect(field.box == [70.5, 0, 59, 54])
        field["autoSize"] = .boolean(false)
        field["text"] = .string("AAAA")
        #expect(field.box == [70.5, 0, 59, 54])
        field["_height"] = .number(40)
        #expect(field.box == [70.5, 0, 59, 40])
    }

    @Test func aWrappingFieldKeepsItsWidthAndGrowsDown() throws {
        let field = try Field(text: "AAAA AAAA") {
            $0.multiline = true
            $0.wordWrap = true
        }
        field["autoSize"] = .string("center")
        #expect(field.box == [0, 0, 200, 104])
        field["_width"] = .number(300)
        #expect(field.box == [0, 0, 300, 54])
    }

    @Test(arguments: [("top", 0.0), ("center", -2), ("bottom", -4)])
    func verticalAutoSizeKeepsTheNamedEdge(edge: String, top: Double) throws {
        let field = try Field(text: "A\nB") { $0.multiline = true }
        field["verticalAutoSize"] = .string(edge)
        #expect(field.box == [0, top, 200, 104])
        #expect(field["verticalAlign"] == .string(edge), "both share one edge")
        field["verticalAutoSize"] = .string("none")
        #expect(field["verticalAlign"] == .string("none"))
    }

    @Test func aLineBreakAtTheEndAddsNoLineUnlessThePlayerTypes() throws {
        let still = try Field(text: "A\n") { $0.multiline = true }
        still["autoSize"] = .string("left")
        #expect(still.box == [0, 0, 34, 54])
        let typed = try Field(text: "A\n") {
            $0.multiline = true
            $0.readOnly = false
        }
        typed["autoSize"] = .string("left")
        #expect(typed.box == [0, 0, 34, 104])
    }

    @Test func anEmptyTextLeavesOnlyTheGutters() throws {
        let field = try Field()
        field["autoSize"] = .string("left")
        field["text"] = .string("")
        #expect(field.box == [0, 0, 4, 4])
        #expect(field["textWidth"] == .integer(0))
    }

    /// A larger box stays on the left until the text changes, and goes back at once around
    /// the middle.
    @Test func aWrittenWidthIsSizedAgain() throws {
        let left = try Field()
        left["autoSize"] = .string("left")
        #expect(left.box[2] == 59)
        left["_width"] = .number(100)
        #expect(left.box[2] == 100)
        left["_width"] = .number(20)
        #expect(left.box[2] == 59)
        left["_width"] = .number(100)
        left["text"] = .string("A")
        #expect(left.box[2] == 34)
        let middle = try Field()
        middle["autoSize"] = .string("center")
        #expect(middle.box[0] == 70.5)
        middle["_width"] = .number(79)
        #expect(middle.box == [80.5, 0, 59, 54])
        middle["_x"] = .number(10)
        #expect(middle.box == [10, 0, 59, 54])
    }

    /// The file's flag grows from the left, whatever the alignment, and `autoSize` does not
    /// show it. Writing "none" changes nothing until a script turned it on.
    @Test func theFilesFlagGrowsTheFieldFromTheLeft() throws {
        let right = SWFEditTextLayout(
            align: 1, leftMargin: 0, rightMargin: 100, indent: 0, leading: 0
        )
        let field = try Field(layout: right) { $0.autoSize = true }
        #expect(field["autoSize"] == .string("none"))
        #expect(field["verticalAutoSize"] == .string("none"))
        #expect(field.box == [0, 0, 64, 54], "the right margin counts for right-aligned text")
        field["autoSize"] = .string("none")
        field["text"] = .string("A")
        #expect(field.box == [0, 0, 39, 54])
        field["autoSize"] = .string("left")
        field["autoSize"] = .string("none")
        field["text"] = .string("AAAA")
        #expect(field.box == [0, 0, 39, 54])
    }

    @Test func wordWrapChangesWhatGrows() throws {
        let field = try Field()
        field["autoSize"] = .string("left")
        field["wordWrap"] = .boolean(true)
        #expect(field["wordWrap"] == .boolean(true))
        #expect(field.box == [0, 0, 200, 54])
        let fixed = try Field()
        fixed["verticalAutoSize"] = .string("bottom")
        fixed["multiline"] = .boolean(true)
        #expect(fixed["verticalAutoSize"] == .string("none"))
        #expect(fixed.box == [0, 0, 200, 100])
    }

    /// `_x` shows the old corner after a new format alone.
    @Test func aNewFormatAloneDoesNotMoveTheReportedCorner() throws {
        let field = try Field()
        field["autoSize"] = .string("right")
        #expect(field.box == [141, 0, 59, 54])
        field.node.textFormat = SWFTextFormat(size: 25.6)
        field.node.newTextFormat = field.node.textFormat
        #expect(field.box[0] == 141)
        #expect(field.box[2] < 59)
        field["text"] = .string("AB ")
        #expect(field.box[0] > 141)
    }

    /// Three "A"s are 90 pixels wide, and the inner box is 45 by 96.
    @Test func shrinkScalesTheTextInOneStep() throws {
        let field = try Field(text: "AAA")
        field["textAutoSize"] = .string("shrink")
        #expect(field.layout?.runs.first?.emTwips == 1024, "a text that fits keeps its size")
        field["_width"] = .number(49)
        #expect(field["textWidth"] == .integer(45))
        #expect(field["textHeight"] == .integer(25))
        #expect(field.layout?.runs.first?.emTwips == 511.25, "cut to 1/16 pixel")
        // No multiline and no side: the text stands in the middle of the 96 pixels.
        #expect(field.layout?.runs.first?.glyphs.first?.y == Float(40 + 710 + 400))
        field["_width"] = .number(8)
        #expect(field["textHeight"] == .integer(6), "the lowest line")
    }

    @Test func aWrappedTextKeepsItsLineBreaksWhenItShrinks() throws {
        let field = try Field(text: "AAAA AAAA") {
            $0.multiline = true
            $0.wordWrap = true
        }
        #expect(field["numLines"] == .number(2))
        field["textAutoSize"] = .string("shrink")
        field["_height"] = .number(54)
        #expect(field["numLines"] == .number(2))
        #expect(field["textHeight"] == .integer(50))
        #expect(field["maxscroll"] == .number(1))
    }

    @Test func fitAlsoMakesTheTextLarger() throws {
        let field = try Field()
        field["textAutoSize"] = .string("fit")
        #expect(field["textAutoSize"] == .string("fit"))
        #expect(field["textHeight"] == .integer(96))
        field["autoSize"] = .string("left")
        #expect(field["textHeight"] == .integer(50), "the grown box is the text's own")
    }

    @Test(arguments: [("top", 0.0), ("center", 460.0), ("bottom", 920), ("other", 0)])
    func verticalAlignPlacesAShortText(edge: String, lead: Double) throws {
        let field = try Field()
        field["verticalAlign"] = .string(edge)
        #expect(field.layout?.runs.first?.glyphs.first?.y == Float(40 + 800 + lead))
        #expect(field.box == [0, 0, 200, 100])
    }

    /// Spaces at the end count for a left-aligned line, and not for a centred one.
    @Test func lineMetricsLeaveOutTheGutterAndTheMargins() throws {
        func metrics(_ align: UInt8) throws -> [Double] {
            let layout = SWFEditTextLayout(
                align: align, leftMargin: 100, rightMargin: 0, indent: 0, leading: 60
            )
            let field = try Field(text: "AB ", layout: layout)
            let function = field.node.object.lookup("getLineMetrics")?.property.value
            let result = try #require(AS2Interpreter.invoke(
                in: field.runtime.runtime, function ?? .undefined,
                thisValue: .object(field.node.object), arguments: [.number(0)]
            ).value.objectValue)
            return ["x", "width", "height", "leading"].map { name in
                guard case let .number(value)? = result.lookup(name)?.property.value
                else { return .nan }
                return value
            }
        }
        #expect(try metrics(0) == [5, 65, 50, 3])
        #expect(try metrics(2)[1] == 55)
    }
}
