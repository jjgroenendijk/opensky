// A plain notice line shows once and plays its sound with it.

import OpenSkyEngineTesting
@testable import OpenSkyMenus
import OpenSkyRendering
import Testing

@MainActor
struct HUDNoticeTests {
    @Test func aNoticeShowsWithItsSoundAndARepeatIsSwallowed() throws {
        let renderer = try #require(FakeRendererPort())
        var sounds: [String?] = []
        renderer.swfSoundPlayer = { sounds.append($0) }
        let world = FakeSWFLayerWorld(renderer: renderer)
        let hud = HUDCoordinator(movies: SWFMovieSource(), world: world)

        hud.showNotice("Objective completed", sound: "UIObjectiveNew")
        hud.showNotice("Objective completed", sound: "UIObjectiveNew")

        #expect(hud.shownNotifications == ["Objective completed"])
        #expect(sounds == ["UIObjectiveNew"])
    }
}
