// A menu screen's routes keep it alive: the session stores two screens in their routes only.

import OpenSkyMenus
import OpenSkyMenusInterface
@testable import OpenSkyPlay
import Testing

@MainActor
struct MenuScreensTests {
    @Test func aRouteOwnsItsScreen() {
        weak var released: CreationClubMenuCoordinator?
        let route = {
            let screen = CreationClubMenuCoordinator(menuMode: MenuModeController())
            released = screen
            return MenuScreens.route(screen)
        }()
        #expect(released != nil)
        route.tick(0)
        #expect(route.identifier == CreationClubMenuCoordinator.identifier)
    }
}
