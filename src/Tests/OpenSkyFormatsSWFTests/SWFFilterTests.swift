// PlaceObject3 filter lists and blend modes, and the layers they become in the scene. Filter
// bytes are built in code.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFFilterTests {
    private static let red = SWFColor(red: 255, green: 0, blue: 0, alpha: 255)

    private static func fixed(_ value: Float) -> [UInt8] {
        let raw = UInt32(bitPattern: Int32(value * 65536))
        return (0 ..< 4).map { UInt8(truncatingIfNeeded: raw >> ($0 * 8)) }
    }

    private static func fixed8(_ value: Float) -> [UInt8] {
        let raw = UInt16(bitPattern: Int16(value * 256))
        return [UInt8(truncatingIfNeeded: raw), UInt8(truncatingIfNeeded: raw >> 8)]
    }

    private static func dropShadow(
        rgba: [UInt8] = [0, 0, 0, 255], blur: Float = 0, angle: Float = 0,
        distance: Float = 2, flags: UInt8 = 0x21
    ) -> [UInt8] {
        [0] + rgba + fixed(blur) + fixed(blur) + fixed(angle) + fixed(distance) + fixed8(1)
            + [flags]
    }

    private static func tags(filters: [[UInt8]], blendMode: UInt8? = nil) -> [SWFFixture.Tag] {
        var place3 = SWFDisplayFixture.Place3()
        place3.place.depth = 1
        place3.place.characterId = 10
        place3.filters = filters
        place3.blendMode = blendMode
        return [
            SWFDisplayFixture.rectangleShapeTag(
                characterId: 10, width: 1000, height: 1000, color: red
            ),
            SWFDisplayFixture.placeObject3Tag(place3),
            SWFDisplayFixture.showFrameTag
        ]
    }

    private static func item(alpha: Float = 1) -> SWFSceneItem {
        var color = SWFColorTransform.identity
        color.multiply.w = alpha
        return SWFSceneItem(content: .shape(1), transform: .identity, colorTransform: color)
    }

    private static func layers(_ commands: [SWFSceneCommand]) -> [SWFSceneLayer] {
        commands.compactMap { command in
            if case let .beginLayer(layer) = command { layer } else { nil }
        }
    }

    private static func shadow(glow: Bool = false, blur: Float = 3) -> SWFShadowFilter {
        var shadow = SWFShadowFilter(color: red)
        shadow.blurX = blur
        shadow.blurY = blur
        shadow.distance = 2
        shadow.isGlow = glow
        return shadow
    }

    @Test func aFilterListKeepsEveryKindTheGameDraws() throws {
        let glow = [2, 255, 255, 0, 128] + Self.fixed(6) + Self.fixed(6) + Self.fixed8(2) + [0x80]
        let blur = [1] + Self.fixed(2) + Self.fixed(3) + [0x18]
        let bevel = [3, 255, 255, 255, 128, 0, 0, 0, 255] + Self.fixed(4) + Self.fixed(5)
            + Self.fixed(0.5) + Self.fixed(3) + Self.fixed8(1) + [0xC2]
        let matrix = [UInt8(6)] + (0 ..< 20).flatMap { index -> [UInt8] in
            let raw = Float(index).bitPattern
            return (0 ..< 4).map { UInt8(truncatingIfNeeded: raw >> ($0 * 8)) }
        }
        let shadow = Self.dropShadow(blur: 4, angle: 0.5, flags: 0x41)
        var bits = SWFBitReader(Data([5] + shadow + blur + glow + bevel + matrix))

        let filters = try SWFFilter.parseList(&bits)

        #expect(bits.remainingData.isEmpty)
        #expect(filters.map(\.id) == [0, 1, 2, 3, 6])
        guard
            case let .shadow(dropShadow) = filters[0], case let .shadow(glowFilter) = filters[2],
            case let .bevel(bevelFilter) = filters[3]
        else {
            Issue.record("expected a drop shadow, a glow, and a bevel")
            return
        }
        #expect(dropShadow.blurX == 4 && dropShadow.angle == 0.5 && dropShadow.distance == 2)
        #expect(dropShadow.strength == 1 && dropShadow.isKnockout && !dropShadow.drawsSource)
        #expect(filters[1] == .blur(SWFBlurFilter(x: 2, y: 3, passes: 3)))
        #expect(glowFilter.isGlow && glowFilter.isInner && glowFilter.strength == 2)
        #expect(glowFilter.color == SWFColor(red: 255, green: 255, blue: 0, alpha: 128))
        #expect(bevelFilter.side == .inner && bevelFilter.shadow.isKnockout)
        #expect(bevelFilter.highlight == SWFColor(red: 255, green: 255, blue: 255, alpha: 128))
        #expect(bevelFilter.shadow.blurY == 5 && bevelFilter.shadow.passes == 2)
        #expect(filters[4] == .colorMatrix((0 ..< 20).map(Float.init)))
    }

    @Test(arguments: [(0, 1), (7, 7), (31, 15)])
    func thePassesStayBetweenOneAndFifteen(stored: Int, drawn: Int) {
        #expect(SWFFilter.drawnPasses(stored) == drawn)
    }

    @Test func aDropShadowPutsTheShapeInALayer() throws {
        let movie = try SWFDisplayFixture.movie(tags: Self.tags(filters: [Self.dropShadow()]))
        let commands = SWFScene.build(movie: movie).commands

        #expect(commands.count == 3)
        #expect(commands.last == .endLayer)
        let layer = try #require(Self.layers(commands).first)
        #expect(layer.filter?.id == SWFFilter.dropShadowID)
        #expect(layer.blend == .normal && layer.clipCount == 0 && layer.color == .identity)
        #expect(movie.tally.shadowFlags == ["drop shadow": 1])
    }

    @Test func theRunningMovieMixesTheFilteredObjectWithItsBlendMode() throws {
        let runtime = try SWFRuntimeFixture.started(
            tags: Self.tags(filters: [Self.dropShadow()], blendMode: 8)
        )
        let scene = runtime.makeScene()

        #expect(Self.layers(scene.commands).map(\.blend) == [.add])
        #expect(SWFRuntimeFixture.drawItems(scene).map(\.blend) == [.normal])
    }

    @Test func theLastLayerTakesTheColourTransformOfTheObject() {
        let effects = SWFSceneEffects(
            filters: [.shadow(Self.shadow()), .blur(SWFBlurFilter(x: 4, y: 4))], blendMode: 3
        )
        var state = SWFWalkState.root
        state.color.multiply = SIMD4(0, 1, 1, 0.5)
        state.clipCount = 1

        #expect(effects.colorInside(state.color, onText: false) == .identity)
        #expect(effects.colorInside(state.color, onText: true) == state.color)
        let layers = Self.layers(effects.apply(
            to: [.draw(item: Self.item(), clipCount: 1)], outer: state
        ))

        #expect(layers.map(\.filter?.id) == [SWFFilter.blurID, SWFFilter.dropShadowID])
        #expect(layers.map(\.color) == [state.color, .identity])
        #expect(layers.map(\.blend) == [.multiply, .normal])
        #expect(layers.allSatisfy { $0.clipCount == 1 })
    }

    @Test func filtersTheGameLeavesOutDoNotDraw() {
        let blur = SWFFilter.blur(SWFBlurFilter(x: 1, y: 1))
        let glow = SWFFilter.shadow(Self.shadow(glow: true))
        let commands: [SWFSceneCommand] = [.draw(item: Self.item(), clipCount: 0)]

        let none = SWFSceneEffects(filters: [blur, .other(id: 5)])
        #expect(none.apply(to: commands, outer: .root) == commands)
        let five = SWFSceneEffects(filters: [glow, blur, glow, glow, glow])
        #expect(five.drawnFilters(onText: false).count == 3, "only the first four filters count")
    }

    @Test func strengthAndAClearColourOnAnObject() {
        var strong = Self.shadow()
        strong.strength = 4
        var clear = Self.shadow()
        clear.color.alpha = 0
        let bevels = [UInt8(0), 9].map { alpha in
            SWFFilter.bevel(SWFBevelFilter(
                shadow: clear, highlight: SWFColor(red: 1, green: 1, blue: 1, alpha: alpha)
            ))
        }
        let effects = SWFSceneEffects(filters: [.shadow(strong), .shadow(clear)] + bevels)

        #expect(effects.drawnFilters(onText: false) == [.shadow(Self.shadow()), bevels[1]])
        #expect(effects.drawnFilters(onText: true) == [.shadow(strong)])
    }

    /// The tint changes the red of the shadow; the letters keep the whole transform.
    @Test func aTextFieldTintsItsShadowAlone() {
        var state = SWFWalkState.root
        state.color.multiply = SIMD4(0.2, 1, 1, 0.5)
        state.color.add = SIMD4(0, 1, 0, 0)
        let effects = SWFSceneEffects(
            filters: [.shadow(Self.shadow()), .blur(SWFBlurFilter(x: 4, y: 4))]
        )

        let layers = Self.layers(effects.apply(
            to: [.draw(item: Self.item(), clipCount: 0)], outer: state, onText: true
        ))

        #expect(layers.map(\.color) == [.identity, .identity])
        guard case let .shadow(shadow) = layers.last?.filter else {
            Issue.record("expected the shadow")
            return
        }
        #expect(shadow.color == SWFColor(red: 51, green: 255, blue: 0, alpha: 255))
    }

    @Test func aTextFieldUsesOneShadowAndTheColourOfALaterGlow() {
        let shadow = SWFFilter.shadow(Self.shadow())
        let glow = SWFFilter.shadow(Self.shadow(glow: true, blur: 5))
        let bevel = SWFFilter.bevel(SWFBevelFilter(shadow: Self.shadow(), highlight: Self.red))
        let effects = SWFSceneEffects(filters: [shadow, glow, glow, bevel])

        let drawn = effects.drawnFilters(onText: true)

        #expect(drawn.count == 2 && drawn.first == shadow)
        guard case let .shadow(kept) = drawn.last else {
            Issue.record("expected the glow")
            return
        }
        #expect(kept.isGlow && kept.blurX == 5 && kept.distance == 0)
    }

    @Test(arguments: [
        (UInt8(1), SWFBlend.normal), (2, .normal), (3, .multiply), (4, .normal), (5, .lighten),
        (6, .darken), (8, .add), (9, .subtract), (14, .normal), (99, .normal)
    ] as [(UInt8, SWFBlend)])
    func aSingleDrawMixesItself(mode: UInt8, blend: SWFBlend) {
        let effects = SWFSceneEffects(blendMode: mode)
        var item = Self.item()
        item.blend = blend

        let drawn = effects.apply(to: [.draw(item: Self.item(), clipCount: 2)], outer: .root)

        #expect(drawn == [.draw(item: item, clipCount: 2)])
        #expect(effects.isEmpty == (blend == .normal))
    }

    @Test func anObjectOfTwoDrawsMixesAsOnePicture() {
        let draws: [SWFSceneCommand] = [
            .draw(item: Self.item(), clipCount: 0), .draw(item: Self.item(), clipCount: 0)
        ]
        let mixed = SWFSceneEffects(blendMode: 5).apply(to: draws, outer: .root)

        #expect(mixed.count == 4)
        #expect(Self.layers(mixed) == [SWFSceneLayer(filter: nil, blend: .lighten, clipCount: 0)])
        #expect(SWFSceneEffects(blendMode: 11).apply(to: draws, outer: .root).isEmpty)
        #expect(SWFSceneEffects(blendMode: 12).apply(to: draws, outer: .root).isEmpty)
    }
}
