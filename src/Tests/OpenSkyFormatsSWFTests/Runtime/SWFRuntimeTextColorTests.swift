// The colour and alpha of a field's text under `textColor`, the text format calls, and HTML.
// See docs/skyrim/ui/as2-display-runtime.md#text-colour-and-text-format.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFRuntimeTextColorTests {
    private static let authored = SWFColor(red: 255, green: 255, blue: 255, alpha: 204)
    private let runtime: SWFMovieRuntime
    private let field: SWFDisplayObject

    /// One empty field whose definition is white with alpha 204.
    init() throws {
        runtime = try SWFRuntimeFixture.started(tags: SWFRuntimeFixture.classMovieTags())
        runtime.runtime.globalObject.define(.boolean(true), for: "gfxExtensions")
        field = runtime.createTextField(
            named: "Label", in: runtime.root, depth: 3,
            frame: SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 600)
        )
        let id = try #require(field.characterId)
        runtime.scriptEditTexts[id]?.color = Self.authored
    }

    private var color: SWFColor? {
        runtime.textField(of: field)?.color
    }

    private func call(_ name: String, _ arguments: [AS2Value] = []) throws -> AS2Value {
        let member = field.object.lookup(name)?.property.value ?? runtime.member(name, of: field)
        return try invoke(#require(member?.functionValue), on: field.object, arguments)
    }

    private func invoke(
        _ function: AS2Object, on object: AS2Object, _ arguments: [AS2Value]
    ) -> AS2Value {
        AS2Interpreter.invoke(
            in: runtime.runtime, .object(function), thisValue: .object(object),
            arguments: arguments
        ).value
    }

    private func write(_ name: String, _ value: AS2Value, on format: AS2Value) throws {
        let object = try #require(format.objectValue)
        let setter = try #require(object.lookup(name)?.property.setter)
        _ = invoke(setter, on: object, [value])
    }

    private func read(_ name: String, of format: AS2Value) throws -> AS2Value {
        let object = try #require(format.objectValue)
        return try invoke(#require(object.lookup(name)?.property.getter), on: object, [])
    }

    private func newFormat(color: AS2Value) throws -> AS2Value {
        let constructor = try #require(runtime.runtime.globalValue("TextFormat").objectValue)
        return AS2Interpreter.construct(
            in: runtime.runtime, constructor, arguments: [.undefined, .undefined, color]
        )
    }

    @Test func theFormatRoundTripOfSetTextKeepsTheAlpha() throws {
        runtime.setText("OK", of: field)
        let format = try call("getTextFormat")
        #expect(try read("alpha", of: format) == .number(80))
        runtime.setText("Cancel", of: field)
        _ = try call("setTextFormat", [format])
        #expect(color == Self.authored)
    }

    @Test func aColourOnAFetchedFormatKeepsTheAlphaUntilItIsCleared() throws {
        runtime.setText("OK", of: field)
        let format = try call("getTextFormat")
        try write("color", .number(0xFF0000), on: format)
        _ = try call("setTextFormat", [format])
        #expect(color == SWFColor(red: 255, green: 0, blue: 0, alpha: 204))
        try write("color", .null, on: format)
        #expect(try read("alpha", of: format) == .undefined)
        try write("color", .number(0x00FF00), on: format)
        _ = try call("setTextFormat", [format])
        #expect(color == SWFColor(red: 0, green: 255, blue: 0, alpha: 255))
    }

    @Test func aMadeFormatIsOpaqueAndItsAlphaIsAPercent() throws {
        runtime.setText("OK", of: field)
        let format = try newFormat(color: .number(0x0000FF))
        _ = try call("setTextFormat", [format])
        #expect(color == SWFColor(red: 0, green: 0, blue: 255, alpha: 255))
        try write("alpha", .number(78.43), on: format)
        _ = try call("setTextFormat", [format])
        #expect(color?.alpha == 198)
    }

    @Test func anAlphaAloneChangesOnlyTheAlpha() throws {
        runtime.setText("OK", of: field)
        let format = try newFormat(color: .undefined)
        _ = try call("setTextFormat", [format])
        #expect(color == Self.authored)
        try write("alpha", .number(200), on: format)
        _ = try call("setTextFormat", [format])
        #expect(color == SWFColor(red: 255, green: 255, blue: 255, alpha: 255))
    }

    @Test func theAlphaPropertyNeedsTheExtensions() throws {
        runtime.runtime.globalObject.define(.boolean(false), for: "gfxExtensions")
        runtime.setText("OK", of: field)
        let format = try call("getTextFormat")
        #expect(format.objectValue?.lookup("alpha") == nil)
        _ = try call("setTextFormat", [format])
        #expect(color == Self.authored)
    }

    @Test func aFormatReachesTheTextThatIsThereOrLaterText() throws {
        runtime.setText("old", of: field)
        _ = try call("setNewTextFormat", [newFormat(color: .number(0xFF0000))])
        #expect(color == Self.authored)
        runtime.setText("new", of: field)
        #expect(color == SWFColor(red: 255, green: 0, blue: 0, alpha: 255))
        _ = try call("setTextFormat", [newFormat(color: .number(0x0000FF))])
        #expect(color?.blue == 255)
        runtime.setText("later", of: field)
        #expect(color?.red == 255)
        #expect(color?.blue == 0)
    }

    @Test func textColorIsOpaqueNowAndKeepsTheAlphaForLaterText() {
        runtime.setText("topic", of: field)
        #expect(runtime.setMember("textColor", of: field, to: .number(0x606060)))
        #expect(color == SWFColor(red: 0x60, green: 0x60, blue: 0x60, alpha: 255))
        #expect(runtime.member("textColor", of: field) == .number(0x606060))
        runtime.setText("next", of: field)
        #expect(color == SWFColor(red: 0x60, green: 0x60, blue: 0x60, alpha: 204))
        runtime.setHTMLText("html", of: field)
        #expect(color == Self.authored)
    }

    @Test func textColorCoversTheColoursOfAnHTMLText() {
        runtime.setHTMLText("<font color='#FF0000' alpha='#80'>red</font>", of: field)
        #expect(runtime.textStyles(of: field).spans.first?.color?.red == 255)
        #expect(runtime.textStyles(of: field).spans.first?.alpha == 0x80)
        #expect(runtime.setMember("textColor", of: field, to: .number(0x00FF00)))
        #expect(runtime.textStyles(of: field).spans.first?.color == nil)
        #expect(runtime.textStyles(of: field).spans.first?.alpha == nil)
    }

    @Test func aFontTagKeepsTheAlphaOfTheField() {
        var span = SWFTextStyleSpan(start: 0, color: SWFColor(rgb: 0xFF0000))
        #expect(span.color(over: Self.authored)
            == SWFColor(red: 255, green: 0, blue: 0, alpha: 204))
        span.alpha = 0x80
        #expect(span.color(over: Self.authored).alpha == 0x80)
        let plain = SWFHTMLText.parseStyled("<font alpha='80'>x</font>")
        #expect(plain.styles.spans.first?.alpha == nil)
    }
}
