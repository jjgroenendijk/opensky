// The HUD keeps the crosshair's idle prompt, the target's stat, and the compass places
// until they change.

import OpenSkyFormatsSWF
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct HUDTargetTests {
    @Test func theIdlePromptAndTheTargetStatAreKept() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.setIdlePrompt("Sit")
        #expect(hud.idlePrompt == "Sit")
        hud.setIdlePrompt(nil)
        #expect(hud.idlePrompt == nil)
        let stat = HUDItemStat(value: 7, label: "DAMAGE")
        let item = HUDTargetItem(weight: 9, value: 25, stat: stat)
        hud.updateTargetItem(item)
        #expect(hud.targetItem == item)
        #expect(hud.shownItem == nil, "nothing is under the crosshair")
    }

    @Test func compassPlacesAreKeptUntilTheyChange() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        let place = CompassLocation(position: .zero, isTravelTarget: true)
        hud.updateCompassLocations([place])
        #expect(hud.compassLocations == [place])
        hud.updateCompassLocations([])
        #expect(hud.compassLocations.isEmpty)
    }
}

extension HUDTargetTests {
    /// The readout lists what the movie holds, and no movie is loaded here.
    @Test func withoutAMovieNoMarkerIsShown() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.updateCompass(CompassFrame(player: .zero))
        #expect(hud.compass != nil)
        #expect(hud.shownCompassMarkers.isEmpty)
        #expect(hud.shownFloatingMarkers.isEmpty)
        hud.updateCompass(nil)
        #expect(hud.compass == nil)
    }
}
