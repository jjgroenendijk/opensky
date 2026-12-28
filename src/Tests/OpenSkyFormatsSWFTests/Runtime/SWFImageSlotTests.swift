// Engine pictures in a movie: an image slot adds a bitmap and a shape that draws
// it, `MovieClipLoader.loadClip("img://...")` shows that shape, and a picture file
// exported under its `img://` name draws in an `<img>` tag.

import CoreGraphics
import Foundation
import ImageIO
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFImageSlotTests {
    private static func scene() throws -> SWFMovieScene {
        let movie = try SWFDisplayFixture.movie(tags: [SWFDisplayFixture.showFrameTag])
        return SWFMovieScene(movie: movie).addingImageSlot("Shot", width: 4, height: 2)
    }

    @Test func aSlotAddsABitmapAndAShapeThatFillsWithIt() throws {
        let scene = try Self.scene()
        let slot = try #require(scene.movie.imageSlots["Shot"])
        guard
            case let .bitmap(bitmap)? = scene.movie.characters[slot.bitmapId],
            case let .shape(shape)? = scene.movie.characters[slot.shapeId]
        else {
            Issue.record("the slot characters are missing")
            return
        }
        #expect(bitmap.width == 4 && bitmap.height == 2 && bitmap.pixels.count == 32)
        #expect(shape.bounds == SWFRect(xMin: 0, xMax: 80, yMin: 0, yMax: 40))
        #expect(SWFShapeTessellator.tessellate(shape).runs.count == 1)
        let again = scene.addingImageSlot("Shot", width: 8, height: 8)
        #expect(again.movie.imageSlots["Shot"] == slot)
    }

    /// A 3 by 2 opaque red PNG, written with ImageIO.
    private static func png() throws -> Data {
        var pixels = [UInt8](repeating: 0, count: 3 * 2 * 4)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            pixels[index] = 255
            pixels[index + 3] = 255
        }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let made = unsafe CGImage(
            width: 3, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 12,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
        let image = try #require(made)
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func aPictureFileIsExportedUnderItsName() throws {
        let bitmap = try SWFBitmapDecoder.decodeImageFile(Self.png())
        #expect(bitmap.width == 3 && bitmap.height == 2)
        #expect(bitmap.pixels.prefix(4) == Data([255, 0, 0, 255]))
        let scene = try Self.scene().addingPicture("img://a.png", bitmap: bitmap)
        let id = try #require(scene.movie.exportedNames["img://a.png"])
        guard case let .bitmap(added)? = scene.movie.characters[id] else {
            Issue.record("the picture is missing")
            return
        }
        #expect(added.characterId == id && added.width == 3)
        let again = scene.addingPicture("img://a.png", bitmap: bitmap)
        #expect(again.movie.characters.count == scene.movie.characters.count)
    }

    /// The HUD loads "E.png", a bitmap its own movie exports, and unloads it for no key.
    @Test func loadClipShowsAnExportedBitmapAndUnloadClipTakesItAway() throws {
        let bitmap = try SWFBitmapDecoder.decodeImageFile(Self.png())
        let scene = try Self.scene().addingPicture("E.png", bitmap: bitmap).addingPictureShapes()
        let runtime = SWFMovieRuntime(movieScene: scene)
        runtime.start()
        let target = SWFDisplayObject(content: .clip(nil))
        runtime.root.addChild(target, atDepth: 1)
        let loader = try Self.loader(runtime)
        func load(_ name: String) -> AS2Value {
            Self.call("loadClip", on: loader, [.string(name), .object(target.object)], runtime)
        }
        #expect(load("Q.png") == .boolean(false))
        #expect(load("E.png") == .boolean(true))
        #expect(load("E.png") == .boolean(true))
        #expect(target.children.count == 1, "a second picture replaces the first")
        Self.call("unloadClip", on: loader, [.object(target.object)], runtime)
        #expect(target.children.isEmpty)
    }

    @Test func loadClipShowsThePictureAndReportsInit() throws {
        let runtime = try SWFMovieRuntime(movieScene: Self.scene())
        runtime.start()
        let target = SWFDisplayObject(content: .clip(nil))
        runtime.root.addChild(target, atDepth: 1)
        let loader = try Self.loader(runtime)
        var initialized = 0
        let listener = runtime.runtime.makeObject()
        AS2Runtime.method(runtime.runtime, on: listener, name: "onLoadInit") { _ in
            initialized += 1
            return .undefined
        }
        Self.call("addListener", on: loader, [.object(listener)], runtime)
        let started = Self.call(
            "loadClip",
            on: loader,
            [.string("img://Shot"), .object(target.object)],
            runtime
        )
        #expect(started == .boolean(true))
        #expect(target.children.count == 1)
        runtime.advance()
        runtime.advance()
        #expect(initialized == 1)
        let missing = Self.call(
            "loadClip",
            on: loader,
            [.string("img://Other"), .object(target.object)],
            runtime
        )
        #expect(missing == .boolean(false))
    }

    private static func loader(_ runtime: SWFMovieRuntime) throws -> AS2Object {
        let constructor = try #require(runtime.runtime.globalValue("MovieClipLoader").objectValue)
        let prototype = constructor.lookup("prototype")?.property.value.objectValue
        let loader = AS2Object(prototype: prototype ?? runtime.runtime.objectPrototype)
        AS2Interpreter.invoke(in: runtime.runtime, .object(constructor), thisValue: .object(loader))
        return loader
    }

    @discardableResult
    private static func call(
        _ name: String, on object: AS2Object, _ arguments: [AS2Value], _ runtime: SWFMovieRuntime
    ) -> AS2Value {
        let function = object.lookup(name)?.property.value ?? .undefined
        return AS2Interpreter.invoke(
            in: runtime.runtime,
            function,
            thisValue: .object(object),
            arguments: arguments
        )
        .value
    }
}
