// The map markers that reach the compass, and the discovery distance.

import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyWorldInterface
import Testing

struct CompassLocationTests {
    private func site(
        _ x: Float, name: String = "Riverwood", visible: Bool = false, travel: Bool = false
    ) -> MapMarkerSite {
        MapMarkerSite(
            key: .plugin(name: "Skyrim.esm", objectID: UInt32(x) + 1),
            name: name,
            position: SIMD3(x, 0, 0),
            state: MapMarkerState(isVisible: visible, isDiscovered: false, canTravelTo: travel),
            iconType: 7
        )
    }

    private func shown(
        _ sites: [MapMarkerSite], isEnabled: (ReferenceKey) -> Bool = { _ in true }
    ) -> [CompassLocation] {
        MapMarkerRules.compassLocations(
            sites, player: .zero, settings: .vanilla, isEnabled: isEnabled
        )
    }

    @Test func everyMarkerHasTheSameReachAndOnlyATravelTargetHasTheNormalForm() {
        let places = shown([
            site(15000), site(15001, visible: true), site(15002, visible: true, travel: true)
        ])
        #expect(places.map(\.isTravelTarget) == [false, false, true])
        #expect(places.allSatisfy { $0.iconType == 7 })
    }

    @Test func aMarkerWithoutANameShowsAndATooDistantOneDoesNot() {
        #expect(shown([site(100, name: ""), site(20200)]).map(\.position.x) == [100])
    }

    @Test func aDisabledMarkerIsHidden() {
        let hidden = site(100)
        let places = shown([hidden, site(200)]) { $0 != hidden.key }
        #expect(places.map(\.position.x) == [200])
    }

    @Test func aRadiusOfItsOwnReplacesTheDiscoveryDistance() {
        var wide = site(1500)
        wide.revealRadius = 2000
        var narrow = site(900)
        narrow.revealRadius = 500
        var sites = [wide, narrow, site(999), site(1000)]
        _ = MapMarkerRules.discover(&sites, player: .zero, settings: .vanilla)
        #expect(sites.map(\.state.canTravelTo) == [true, false, true, false])
    }

    @Test func aVisibleMarkerThatIsNoTravelTargetIsDiscovered() {
        var sites = [site(100, visible: true), site(200, visible: true, travel: true)]
        let changes = MapMarkerRules.discover(&sites, player: .zero, settings: .vanilla)
        #expect(changes == [.discovered(sites[0].key, name: "Riverwood")])
    }
}
