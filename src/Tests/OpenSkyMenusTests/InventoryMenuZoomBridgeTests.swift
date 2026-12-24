// The item zoom's calls into and out of the inventory movie, on a synthetic root.

import OpenSkyFormatsSWF
@testable import OpenSkyMenus
import Testing

@MainActor
struct InventoryMenuZoomBridgeTests {
    @Test func aZoomSwitchesTheMoviesFade() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(runtime: runtime, names: ["ToggleMenuFade"])
        InventoryMenuMovieBridge.toggleFade(runtime: runtime)
        #expect(log.names == ["ToggleMenuFade"])
        #expect(InventoryMenuMovieBridge.isFadedIn(runtime: runtime), "a movie without the flag")
    }

    @Test func eachWheelStepReachesTheMovieAlone() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        #expect(!InventoryMenuMovieBridge.turnWheel(steps: -2, runtime: runtime))
    }

    @Test(arguments: [(1.0, 1), (-1.0, -1), (0.0, 0)])
    func theMoviesZoomCallCarriesItsStep(delta: Double, step: Int) {
        let action = InventoryMenuMovieBridge.action(
            named: "ZoomItemModel", arguments: [.number(delta)]
        )
        #expect(action == .zoomStep(step))
        #expect(InventoryMenuMovieBridge.action(named: "ZoomItemModel", arguments: [])
            == .zoomStep(0))
    }
}
