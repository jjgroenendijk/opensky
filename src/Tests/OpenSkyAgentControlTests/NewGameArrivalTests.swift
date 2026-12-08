// A new game counts as arrived only with no menu, no loading cover, no screen fade, and
// for the cart ride the HUD's cart mode.

import OpenSkyAgentControl
import Testing

struct NewGameArrivalTests {
    private func menu(open: [String], covering: Bool = false, cartMode: Bool = false) -> AgentJSON {
        [
            "open": .array(open.map { .string($0) }),
            "loading": ["covering": .bool(covering)],
            "hud": ["cartMode": .bool(cartMode)]
        ]
    }

    private let clear: AgentJSON = ["screenFade": .null]

    @Test
    func aScreenFadeStillHidesTheWorld() {
        let fading: AgentJSON = ["screenFade": ["cover": 0.4]]
        #expect(NewGameArrival(menu: menu(open: []), frame: fading, cartRide: false) == .loading)
        let gone: AgentJSON = ["screenFade": ["cover": 0]]
        #expect(NewGameArrival(menu: menu(open: []), frame: gone, cartRide: false) == .arrived)
    }

    @Test
    func theMainMenuIsTheTitle() {
        #expect(NewGameArrival(menu: menu(open: ["Main Menu"]), frame: clear, cartRide: true) ==
            .onTitle)
    }

    @Test
    func aLoadingMenuOrCoverIsStillLoading() {
        #expect(NewGameArrival(menu: menu(open: ["LoadingMenu"]), frame: clear, cartRide: false) ==
            .loading)
        #expect(
            NewGameArrival(menu: menu(open: [], covering: true), frame: clear, cartRide: false) ==
                .loading
        )
    }

    @Test
    func theCartRideWaitsForCartMode() {
        #expect(NewGameArrival(menu: menu(open: []), frame: clear, cartRide: true) == .loading)
        #expect(
            NewGameArrival(menu: menu(open: [], cartMode: true), frame: clear, cartRide: true) ==
                .arrived
        )
        #expect(NewGameArrival(menu: menu(open: []), frame: clear, cartRide: false) == .arrived)
    }
}
