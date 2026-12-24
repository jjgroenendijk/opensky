// The CPU half of filtered and blended SWF objects: which draws go into a layer's box, and the
// quad that mixes the box into the picture. The movie is built in code: 400 by 300 pixels, with
// one square of 50 pixels and one text field with two glyphs.

import Metal
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct SWFLayerBuildTests {
    private static let red = SWFColor(red: 255, green: 0, blue: 0, alpha: 255)
    private static let square = SWFSceneItem(
        content: .shape(10), transform: .identity, colorTransform: .identity
    )
    private static let text = SWFSceneItem(
        content: .editText(11), transform: .identity, colorTransform: .identity
    )
    private static let faded: SWFColorTransform = {
        var color = SWFColorTransform.identity
        color.multiply = SIMD4(0.2, 1, 1, 0.5)
        return color
    }()

    private static let shadow: SWFFilter = {
        var shadow = SWFShadowFilter(color: red)
        shadow.distance = 2
        return .shadow(shadow)
    }()

    /// "AB" in letters of 50 pixels.
    private static func textTag() -> SWFFixture.Tag {
        var field = SWFEditTextBodyBuilder()
        field.characterId = 11
        field.bounds = SWFRect(xMin: 0, xMax: 6000, yMin: 0, yMax: 3000)
        field.flags.hasText = true
        field.flags.hasFont = true
        field.flags.hasTextColor = true
        field.fontID = 1
        field.fontHeight = 1000
        field.color = red
        field.initialText = "AB"
        return SWFFixture.Tag(code: 37, body: field.build())
    }

    private static func frame(
        _ commands: [SWFSceneCommand], textureSize: Int = 1024, opacity: Float = 1
    ) throws -> SWFFrameBuilder {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let movie = try SWFDisplayFixture.movie(tags: [
            SWFDisplayFixture.rectangleShapeTag(
                characterId: 10, width: 1000, height: 1000, color: red
            ),
            SWFFixture.Tag(code: 48, body: SWFFontBodyBuilder.abFont(fontID: 1).build()),
            textTag(),
            SWFDisplayFixture.showFrameTag
        ])
        let resources = try SWFMovieResources(
            device: device, scene: SWFMovieScene(movie: movie), generation: 1
        )
        _ = try resources.update(
            scene: SWFScene(commands: commands, skippedPlacements: 0), device: device
        )
        #expect(resources.hasLayers)
        var frame = SWFFrameBuilder(
            movie: resources, viewport: SIMD2(400, 300), contentScale: 1,
            glyphAtlas: UIGlyphAtlas(),
            packer: SWFLayerPacker(size: SIMD2(repeating: textureSize))
        )
        frame.opacity = opacity
        frame.build()
        return frame
    }

    /// The colour of the shadow stays whole on an object; a text field's is multiplied by its
    /// alpha.
    @Test(arguments: [(false, Float(1)), (true, 128.0 / 255)] as [(Bool, Float)])
    func aHalfClearWhiteShadow(isText: Bool, white: Float) throws {
        let half = SWFColor(red: 255, green: 255, blue: 255, alpha: 128)
        var layer = SWFSceneLayer(
            filter: .shadow(SWFShadowFilter(color: half)), blend: .normal, clipCount: 0
        )
        layer.isText = isText
        let mix = try Self.mix(Self.frame([
            .beginLayer(layer), .draw(item: Self.square, clipCount: 0), .endLayer
        ]))
        #expect(simd_distance(mix.color, SIMD4(white, white, white, 128.0 / 255)) < 1e-5)
    }

    private static func begin(
        _ filter: SWFFilter?, blend: SWFBlend = .normal, clipCount: Int = 0,
        color: SWFColorTransform = .identity
    ) -> SWFSceneCommand {
        var layer = SWFSceneLayer(filter: filter, blend: blend, clipCount: clipCount)
        layer.color = color
        return .beginLayer(layer)
    }

    private static func mix(_ frame: SWFFrameBuilder) throws -> SWFLayerUniforms {
        let op = try #require(frame.ops.last)
        guard case let .layer(layer) = frame.uniforms[op.uniformIndex] else {
            Issue.record("the last draw is no layer")
            return SWFLayerUniforms()
        }
        return layer
    }

    @Test func aLayerSlotFitsTheRing() {
        #expect(MemoryLayout<SWFLayerUniforms>.stride <= 256)
        #expect(MemoryLayout<SWFDrawUniforms>.stride <= 256)
    }

    @Test func aShadowedShapeDrawsIntoABoxAndMixesOnce() throws {
        let frame = try Self.frame([
            Self.begin(Self.shadow, blend: .multiply, color: Self.faded),
            .draw(item: Self.square, clipCount: 0), .endLayer
        ], opacity: 0.5)

        #expect(frame.skipped == 0 && frame.ops.count == 1 && frame.layers.count == 1)
        let layer = try #require(frame.layers.first)
        #expect(layer.depth == 0 && layer.content == .first && layer.blur != nil)
        #expect(layer.ops.count == 1)
        #expect(layer.size == SIMD2(56, 56), "50 pixels, and 3 on each side for the shadow")
        let mix = try Self.mix(frame)
        #expect(mix.kind == UInt32(SWFLayerKind.shadow.rawValue))
        #expect(mix.flags == 0)
        #expect(mix.blendMode == SWFBlend.multiply.rawValue)
        #expect(simd_distance(mix.offset, SIMD2(2, 0)) < 1e-4)
        #expect(mix.opacity == 0.5 && mix.color == SIMD4(1, 0, 0, 1))
        #expect(mix.tintMultiply == Self.faded.multiply && mix.tintAdd == .zero)
        #expect(mix.layerRect == SIMD4(0, 0, 56, 56))
    }

    @Test func aShadowedTextDrawsItsGlyphsIntoABox() throws {
        let frame = try Self.frame([
            Self.begin(Self.shadow), .draw(item: Self.text, clipCount: 0), .endLayer
        ])

        #expect(frame.skipped == 0 && frame.ops.count == 1 && frame.layers.count == 1)
        let layer = try #require(frame.layers.first)
        let op = try #require(layer.ops.first)
        #expect(layer.ops.count == 1 && op.usesGlyphBuffer)
        #expect(op.glyphCount == 2 && op.vertexCount == 12)
        // The box holds the glyphs, and it is smaller than the field of 300 by 150 pixels.
        #expect(layer.size.x > 6 && layer.size.x < 150)
        #expect(layer.size.y > 6 && layer.size.y < 100)
    }

    /// The square lands 3 pixels inside its box, whatever the size of the texture.
    @Test func theDrawMovesIntoTheBox() throws {
        let frame = try Self.frame([
            Self.begin(Self.shadow), .draw(item: Self.square, clipCount: 0), .endLayer
        ])
        let op = try #require(frame.layers.first?.ops.first)
        guard case let .draw(draw) = frame.uniforms[op.uniformIndex] else {
            Issue.record("the layer's draw is no shape")
            return
        }
        let corner = SIMD2(
            (draw.transformTranslation.x + 1) / 2 * 1024,
            (1 - draw.transformTranslation.y) / 2 * 1024
        )
        #expect(simd_distance(corner, SIMD2(3, 3)) < 1e-2)
    }

    @Test func aLayerInsideAnotherUsesTheOtherTexture() throws {
        let frame = try Self.frame([
            Self.begin(.colorMatrix((0 ..< 20).map(Float.init)), color: Self.faded),
            Self.begin(.blur(SWFBlurFilter(x: 3, y: 3))),
            .draw(item: Self.square, clipCount: 0), .endLayer, .endLayer
        ])

        #expect(frame.layers.map(\.depth) == [1, 0])
        #expect(frame.layers.map(\.content) == [.second, .first])
        #expect(frame.layers.map { $0.blur != nil } == [true, false])
        #expect(frame.layers[0].origin != frame.layers[1].origin)
        let mix = try Self.mix(frame)
        #expect(simd_distance(mix.matrixAdd, SIMD4(4, 9, 14, 19) / 255) < 1e-6)
        #expect(mix.matrixRows.columns.1 == SIMD4(1, 6, 7, 8), "the red multiplier goes first")
        #expect(mix.tintMultiply == SIMD4(1, 1, 1, 0.5))
    }

    @Test(arguments: [
        (SWFBevelFilter.Side.inner, SWFLayerFlag.inner.rawValue), (.outer, 0), (.full, 0)
    ] as [(SWFBevelFilter.Side, SWFLayerFlag.RawValue)])
    func aBevelKeepsItsSide(side: SWFBevelFilter.Side, flags: SWFLayerFlag.RawValue) throws {
        var bevel = SWFBevelFilter(
            shadow: SWFShadowFilter(color: SWFColor(red: 0, green: 0, blue: 255, alpha: 255)),
            highlight: Self.red
        )
        bevel.side = side
        bevel.shadow.isKnockout = true
        let mix = try Self.mix(Self.frame([
            Self.begin(.bevel(bevel)), .draw(item: Self.square, clipCount: 0), .endLayer
        ]))
        #expect(mix.kind == UInt32(SWFLayerKind.bevel.rawValue))
        #expect(mix.flags == UInt32(flags | SWFLayerFlag.knockout.rawValue))
        #expect(mix.highlight == SIMD4(1, 0, 0, 1) && mix.color == SIMD4(0, 0, 1, 1))
    }

    @Test func masksAroundALayerCutItsMixOnly() throws {
        let frame = try Self.frame([
            .beginClip(masks: [Self.square]),
            Self.begin(nil, blend: .add, clipCount: 1), .draw(item: Self.square, clipCount: 1),
            .endLayer, .endClip(masks: [Self.square])
        ])

        guard
            case let .content(inside, _) = frame.layers.first?.ops.first?.kind,
            frame.ops.count == 3, case let .layer(around, _) = frame.ops[1].kind
        else {
            Issue.record("expected a mask, a layer, and a mask")
            return
        }
        #expect(inside == 0 && around == 1)
        #expect(frame.ops[0].isMask && frame.ops[2].isMask && !frame.ops[1].isMask)
    }

    @Test func aFullTextureDrawsTheObjectWithoutItsEffect() throws {
        let frame = try Self.frame([
            Self.begin(Self.shadow, color: Self.faded), .draw(item: Self.square, clipCount: 0),
            .endLayer
        ], textureSize: 16)

        #expect(frame.packer.isFull && frame.layers.isEmpty && frame.skipped == 1)
        let op = try #require(frame.ops.first)
        guard case let .draw(draw) = frame.uniforms[op.uniformIndex] else {
            Issue.record("expected the shape")
            return
        }
        #expect(draw.colorMultiply == Self.faded.multiply)
    }

    @Test func anEmptyLayerDrawsNothing() throws {
        let frame = try Self.frame([Self.begin(Self.shadow), .endLayer])
        #expect(frame.ops.isEmpty && frame.layers.isEmpty && !frame.packer.isFull)
    }
}
