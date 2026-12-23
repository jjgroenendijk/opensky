// A button is hit on the characters its HitTest records place, whatever it draws, and a
// morph shape a button record places shows its start form.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct SWFRuntimeButtonAreaTests {
    /// A 2000x1200 twip drawing with the hit characters of `area`, at the stage origin.
    private static func button(
        area: [UInt16], shown: [UInt16] = [1], extra: [SWFFixture.Tag] = []
    ) throws -> (runtime: SWFMovieRuntime, node: SWFDisplayObject) {
        let records = shown.map {
            SWFButtonFixture.Record(states: [.up, .over, .down], characterId: $0, depth: 1)
        } + area.map {
            SWFButtonFixture.Record(states: .hitTest, characterId: $0, depth: 2)
        }
        let runtime = try SWFRuntimeFixture.started(tags: [
            SWFRuntimeFixture.rectangle(id: 1),
            SWFRuntimeFixture.rectangle(id: 2, width: 600, height: 600)
        ] + extra + [
            SWFButtonFixture.defineButton2Tag(characterId: 9, records: records),
            SWFRuntimeFixture.place(9, depth: 1, name: "button"),
            SWFDisplayFixture.showFrameTag
        ])
        return try (runtime, #require(runtime.root.child(named: "button")))
    }

    @Test func aDrawnButtonIsHitOnlyInsideItsSmallerArea() throws {
        let (runtime, node) = try Self.button(area: [2])
        #expect(runtime.hitTest(stageTwips: SIMD2(300, 300)).target === node)
        let outside = runtime.hitTest(stageTwips: SIMD2(1500, 900))
        #expect(outside.target == nil)
        #expect(outside.topmost?.characterId == 1)
        runtime.handle(.pointerMoved(x: 75, y: 45))
        #expect(node.currentFrame == 0)
        runtime.handle(.pointerMoved(x: 15, y: 15))
        #expect(node.currentFrame == 1)
    }

    @Test func aButtonThatDrawsNothingIsHitInsideItsArea() throws {
        let (runtime, node) = try Self.button(area: [2], shown: [])
        let hit = runtime.hitTest(stageTwips: SIMD2(300, 300))
        #expect(hit.target === node)
        #expect(hit.topmost === node)
        #expect(runtime.hitTest(stageTwips: SIMD2(700, 300)).target == nil)
    }

    @Test func aButtonWithNoHitRecordIsNeverHit() throws {
        let (runtime, _) = try Self.button(area: [])
        #expect(runtime.hitTest(stageTwips: SIMD2(300, 300)).target == nil)
    }

    /// A sprite's first frame, static text, a text field, and a nested button all give an area.
    @Test(arguments: [
        (4, SIMD2(700, 100)), (5, SIMD2(3000, 350)), (6, SIMD2(3000, 700)), (7, SIMD2(500, 500))
    ] as [(UInt16, SIMD2<Float>)])
    func everyKindOfCharacterGivesAnArea(id: UInt16, point: SIMD2<Float>) throws {
        var text = SWFTextBodyBuilder(characterId: 5)
        text.bounds = SWFRect(xMin: 0, xMax: 4000, yMin: 0, yMax: 400)
        var field = SWFEditTextBodyBuilder()
        field.characterId = 6
        let (runtime, node) = try Self.button(area: [id], extra: [
            SWFDisplayFixture.spriteTag(characterId: 4, frameCount: 1, tags: [
                SWFRuntimeFixture.place(2, depth: 1, translateX: 400),
                SWFDisplayFixture.showFrameTag
            ]),
            SWFFixture.Tag(code: 11, body: text.build()),
            SWFFixture.Tag(code: 37, body: field.build()),
            SWFButtonFixture.defineButton2Tag(
                characterId: 7, records: [.init(states: .hitTest, characterId: 2, depth: 1)]
            )
        ])
        #expect(runtime.hitTest(stageTwips: point).target === node)
        #expect(runtime.hitTest(stageTwips: SIMD2(5000, 5000)).target == nil)
    }

    @Test func aHitRecordOfAMissingCharacterOrItselfGivesNoArea() throws {
        let (runtime, _) = try Self.button(area: [9, 40])
        #expect(runtime.hitTest(stageTwips: SIMD2(300, 300)).target == nil)
    }

    @Test func aMorphInAButtonDrawsItsStartForm() throws {
        let movie = try SWFDisplayFixture.movie(tags: [
            SWFMorphShapeFixture.tag(characterId: 7),
            SWFButtonFixture.defineButton2Tag(
                characterId: 9, records: [.init(states: [.up, .hitTest], characterId: 7, depth: 1)]
            ),
            SWFRuntimeFixture.place(9, depth: 1),
            SWFDisplayFixture.showFrameTag
        ])
        let id = try #require(movie.button(9)?.records.first?.characterId)
        #expect(movie.shape(id)?.bounds.xMax == 100)
        let items = SWFRuntimeFixture.drawItems(SWFScene.build(movie: movie))
        #expect(items.map(\.content) == [.shape(id)])
    }
}
