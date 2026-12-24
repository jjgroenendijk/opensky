// `filters` and `blendMode` from ActionScript, and the `flash.filters` classes with the defaults
// of the Adobe ActionScript 2.0 reference.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFScriptFilterTests {
    /// A started movie with one shape.
    private static func started() throws -> (runtime: SWFMovieRuntime, shape: SWFDisplayObject) {
        let runtime = try SWFRuntimeFixture.started(tags: [
            SWFRuntimeFixture.rectangle(id: 1), SWFRuntimeFixture.place(1, depth: 1),
            SWFDisplayFixture.showFrameTag
        ])
        return try (runtime, #require(runtime.root.children.first))
    }

    private static func make(
        _ name: String, _ arguments: [AS2Value], in runtime: SWFMovieRuntime
    ) throws -> AS2Object {
        let flash = try #require(runtime.runtime.globalValue("flash").objectValue)
        let package = try #require(flash.lookup("filters")?.property.value.objectValue)
        let constructor = try #require(package.lookup(name)?.property.value.objectValue)
        let prototype = constructor.lookup("prototype")?.property.value.objectValue
        let instance = AS2Object(prototype: prototype)
        AS2Interpreter.invoke(
            in: runtime.runtime, .object(constructor), thisValue: .object(instance),
            arguments: arguments
        )
        return instance
    }

    private static func set(
        _ filters: [AS2Object], on shape: SWFDisplayObject, in runtime: SWFMovieRuntime
    ) {
        let list = runtime.runtime.makeArray(filters.map(AS2Value.object))
        #expect(runtime.setMember("filters", of: shape, to: .object(list)))
    }

    /// The filters as the script reads them back.
    private static func read(
        _ shape: SWFDisplayObject, in runtime: SWFMovieRuntime
    ) throws -> [AS2Object] {
        let list = try #require(runtime.member("filters", of: shape)?.objectValue)
        return (0 ..< (list.arrayLength ?? 0)).compactMap { list.element(at: $0).objectValue }
    }

    private static func value(_ name: String, of object: AS2Object?) -> AS2Value {
        object?.lookup(name)?.property.value ?? .undefined
    }

    private static func number(_ name: String, of object: AS2Object?) -> Double {
        AS2Fixture.number(value(name, of: object))
    }

    @Test func aFilterWithNoArgumentsHasTheDefaults() throws {
        let (runtime, shape) = try Self.started()
        try Self.set(
            ["DropShadowFilter", "GlowFilter", "BlurFilter", "BevelFilter"].map {
                try Self.make($0, [], in: runtime)
            },
            on: shape, in: runtime
        )

        let filters = shape.effects.filters
        try #require(filters.count == 4)
        guard
            case let .shadow(shadow) = filters[0], case let .shadow(glow) = filters[1],
            case let .bevel(bevel) = filters[3]
        else {
            Issue.record("expected a shadow, a glow, and a bevel")
            return
        }
        #expect(shadow.distance == 4 && abs(shadow.angle - .pi / 4) < 1e-5)
        #expect(shadow.blurX == 4 && shadow.strength == 1 && shadow.drawsSource)
        #expect(glow.isGlow && glow.blurY == 6 && glow.strength == 2)
        #expect(glow.color == SWFColor(red: 255, green: 0, blue: 0, alpha: 255))
        #expect(filters[2] == .blur(SWFBlurFilter(x: 4, y: 4)))
        #expect(bevel.side == .inner && bevel.shadow.distance == 4)
        #expect(bevel.highlight == SWFColor(red: 255, green: 255, blue: 255, alpha: 255))
    }

    @Test func aSetFilterDrawsAndReadsBackAsANewObject() throws {
        let (runtime, shape) = try Self.started()
        let given: [AS2Value] = [
            .number(6), .number(90), .number(0x102030), .number(0.5), .number(8), .number(2),
            .number(3), .number(2), .boolean(true), .boolean(true), .boolean(true)
        ]
        let made = try Self.make("DropShadowFilter", given, in: runtime)
        Self.set([made], on: shape, in: runtime)

        let scene = runtime.makeScene()
        #expect(scene.commands.count == 3, "a layer around the shape")
        let back = try #require(try Self.read(shape, in: runtime).first)
        #expect(back !== made)
        #expect(Self.number("distance", of: back) == 6)
        #expect(abs(Self.number("angle", of: back) - 90) < 1e-4)
        #expect(Self.number("color", of: back) == 0x102030)
        #expect(abs(Self.number("alpha", of: back) - 0.5) < 0.01)
        #expect(Self.number("blurX", of: back) == 8 && Self.number("quality", of: back) == 2)
        for flag in ["inner", "knockout", "hideObject"] {
            #expect(Self.value(flag, of: back) == .boolean(true))
        }
    }

    @Test(arguments: ["inner", "outer", "full"])
    func aBevelKeepsItsType(type: String) throws {
        let (runtime, shape) = try Self.started()
        let bevel = try Self.make("BevelFilter", [], in: runtime)
        bevel.assign(.string(type), for: "type")
        bevel.assign(.number(0x0000FF), for: "shadowColor")
        Self.set([bevel], on: shape, in: runtime)

        let back = try Self.read(shape, in: runtime).first
        #expect(Self.value("type", of: back) == .string(type))
        #expect(Self.number("shadowColor", of: back) == 255)
        #expect(Self.number("highlightAlpha", of: back) == 1)
    }

    @Test func aColourMatrixNeedsTwentyNumbers() throws {
        let (runtime, shape) = try Self.started()
        let matrix = { (count: Int) in
            AS2Value.object(runtime.runtime.makeArray((0 ..< count).map(AS2Value.integer)))
        }
        try Self.set([
            Self.make("ColorMatrixFilter", [matrix(20)], in: runtime),
            Self.make("ColorMatrixFilter", [matrix(3)], in: runtime),
            Self.make("BlurFilter", [.number(9), .number(.infinity)], in: runtime),
            runtime.runtime.makeObject()
        ], on: shape, in: runtime)

        #expect(shape.effects.filters == [
            .colorMatrix((0 ..< 20).map(Float.init)), .blur(SWFBlurFilter(x: 9, y: 0))
        ])
        let back = try Self.read(shape, in: runtime)
        #expect(Self.value("matrix", of: back.first).objectValue?.arrayLength == 20)
        #expect(Self.number("blurX", of: back.last) == 9)
    }

    @Test func aCloneIsAnotherFilterWithTheSameValues() throws {
        let (runtime, shape) = try Self.started()
        let glow = try Self.make("GlowFilter", [.number(0x00FF00)], in: runtime)
        let clone = try #require(AS2Interpreter.invoke(
            in: runtime.runtime, Self.value("clone", of: glow), thisValue: .object(glow),
            arguments: []
        ).value.objectValue)

        #expect(clone !== glow)
        Self.set([clone], on: shape, in: runtime)
        guard case let .shadow(shown) = shape.effects.filters.first else {
            Issue.record("expected the glow")
            return
        }
        #expect(shown.isGlow && shown.color.green == 255)
        #expect(runtime.setMember("filters", of: shape, to: .undefined))
        #expect(shape.effects.filters.isEmpty)
    }

    @Test func aScriptSetsTheBlendModeByNameOrNumber() throws {
        let (runtime, shape) = try Self.started()
        #expect(runtime.member("blendMode", of: shape) == .string("normal"))

        #expect(runtime.setMember("blendMode", of: shape, to: .string("multiply")))
        #expect(shape.effects.blendMode == 3)
        #expect(SWFRuntimeFixture.drawItems(runtime.makeScene()).first?.blend == .multiply)
        #expect(runtime.setMember("blendMode", of: shape, to: .number(8)))
        #expect(runtime.member("blendMode", of: shape) == .string("add"))
        #expect(runtime.setMember("blendMode", of: shape, to: .number(.nan)))
        #expect(shape.effects.blendMode == 1)
    }
}
