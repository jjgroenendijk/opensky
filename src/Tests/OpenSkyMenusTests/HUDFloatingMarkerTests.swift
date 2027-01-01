// The floating quest markers over a synthetic HUD movie.

@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

struct HUDFloatingMarkerTests {
    private let runtime: SWFMovieRuntime
    private let holder: SWFDisplayObject

    init() throws {
        runtime = try SWFRuntimeFixture.started(tags: [
            SWFRuntimeFixture.rectangle(id: 1),
            SWFDisplayFixture.spriteTag(characterId: 2, frameCount: 2, tags: [
                SWFDisplayFixture.frameLabelTag("Quest"),
                SWFRuntimeFixture.place(1, depth: 1, name: "art"),
                SWFDisplayFixture.showFrameTag,
                SWFDisplayFixture.frameLabelTag("QuestDoor"),
                SWFDisplayFixture.showFrameTag
            ]),
            SWFDisplayFixture.exportAssetsTag([(2, HUDMovieBridge.floatingMarkerLinkage)]),
            SWFDisplayFixture.showFrameTag
        ])
        let target = SWFDisplayObject(content: .clip(nil))
        target.name = "HUDMovieBaseInstance"
        runtime.root.addChild(target, atDepth: 1)
        holder = SWFDisplayObject(content: .clip(nil))
        holder.name = "FloatingQuestMarkerInstance"
        target.addChild(holder, atDepth: 1)
        // The holder of the real movie stands at the origin of a clip that is moved itself.
        runtime.setDisplayProperty(.positionX, of: target, to: .number(7))
        runtime.setDisplayProperty(.positionY, of: target, to: .number(8))
        runtime.setDisplayProperty(.positionX, of: holder, to: .number(3))
        runtime.setDisplayProperty(.positionY, of: holder, to: .number(12))
        for (name, value) in [
            ("TopLeftRefX", 50), ("TopLeftRefY", 50), ("BottomRightRefX", 300),
            ("BottomRightRefY", 250)
        ] as [(String, Double)] {
            target.object.define(.number(value), for: name)
        }
    }

    private func clip(_ index: Int) -> SWFDisplayObject? {
        runtime.node(
            atPath: "\(HUDMovieBridge.floatingMarkersPath)/target\(index)", from: runtime.root
        )
    }

    private func value(_ property: AS2DisplayProperty, of clip: SWFDisplayObject) -> AS2Value {
        runtime.displayProperty(property, of: clip)
    }

    private func marker(_ x: Float, _ y: Float, isDoor: Bool = false) -> HUDFloatingMarker {
        HUDFloatingMarker(stagePoint: [x, y], opacityPercent: 50, isDoor: isDoor)
    }

    @Test func aMarkerGetsItsPlaceAlphaAndFrame() throws {
        HUDMovieBridge.setFloatingMarkers(
            [marker(110, 120), marker(200, 100, isDoor: true)], runtime: runtime
        )
        let quest = try #require(clip(0))
        #expect(value(.positionX, of: quest) == .number(100))
        #expect(value(.positionY, of: quest) == .number(100))
        #expect(value(.alpha, of: quest) == .number(50))
        #expect(quest.currentFrame == 0)
        #expect(try #require(clip(1)).currentFrame == 1)
        #expect(clip(2) == nil)
    }

    @Test func aMarkerThatEndsOrLeavesTheRectangleIsHidden() throws {
        HUDMovieBridge.setFloatingMarkers([marker(110, 120), marker(200, 100)], runtime: runtime)
        HUDMovieBridge.setFloatingMarkers([marker(301, 120)], runtime: runtime)
        #expect(try value(.visible, of: #require(clip(0))) == .boolean(false))
        #expect(try value(.visible, of: #require(clip(1))) == .boolean(false))
        HUDMovieBridge.setFloatingMarkers([marker(110, 120)], runtime: runtime)
        #expect(try value(.visible, of: #require(clip(0))) == .boolean(true))
    }

    @Test func aMovieWithoutTheHolderShowsNone() throws {
        let bare = try HUDMovieBridgeTests.makeRuntime()
        HUDMovieBridge.setFloatingMarkers([marker(110, 120)], runtime: bare.runtime)
        #expect(bare.log.order.isEmpty)
    }
}
