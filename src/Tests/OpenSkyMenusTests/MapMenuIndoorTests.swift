// Opening the map indoors: the local map first, the world map on the player marker, and
// the last place outside.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyWorldInterface
import Testing

struct MapMenuIndoorTests {
    @Test @MainActor
    func interiorsOpenTheLocalMap() {
        let world = FakeMapWorld(sites: [])
        world.exteriorWorldspace = nil
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open()
        #expect(menu.mode == .local)
        #expect(world.view?.lookAt == SIMD3(0, 0, 0))
        world.worldMapLimits = nil
        menu.close()
        menu.open(.world)
        #expect(menu.mode == .local)
    }

    /// The toggle shows the world map indoors, its camera on the player marker or, without
    /// one, at the map centre.
    @Test @MainActor
    func theWorldMapIndoorsStartsOnThePlayerMarker() {
        let world = FakeMapWorld(sites: [])
        world.exteriorWorldspace = nil
        world.playerPosition = SIMD3(10, 20, 0)
        world.mapPlayerPosition = SIMD3(5000, 6000, 0)
        world.worldMapLimits = WorldMapLimits(
            minimum: SIMD2(-100_000, -50000), maximum: SIMD2(100_000, 150_000),
            minHeight: 50000, maxHeight: 80000, initialPitch: 50
        )
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(.world)
        #expect(menu.mode == .world)
        #expect(menu.camera?.focus == SIMD2(5000, 6000))
        menu.close()
        world.mapPlayerPosition = nil
        menu.open(.world)
        #expect(menu.camera?.focus == SIMD2(0, 50000))
    }

    /// The place is kept once, at the move inside; walking indoors finds no map marker.
    @Test @MainActor
    func movingIndoorsKeepsTheLastPlaceOutside() {
        let site = MapMarkerSite(
            key: ReferenceKey(resolved: ResolvedFormID(
                plugin: "Skyrim.esm",
                objectID: 1
            )), name: "Near", position: SIMD3(500, 0, 0),
            state: MapMarkerState(isVisible: false, isDiscovered: false, canTravelTo: false),
            iconType: 1
        )
        let world = FakeMapWorld(sites: [site])
        world.exteriorWorldspace = "WhiterunWorld"
        world.playerPosition = SIMD3(20000, -5000, 0)
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        #expect(world.lastExteriorPlace == nil)
        world.exteriorWorldspace = nil
        world.playerPosition = SIMD3(400, 0, 0)
        menu.tick()
        menu.tick()
        #expect(world.lastExteriorPlace == LastExteriorPlace(
            worldspace: "WhiterunWorld", position: SIMD3(20000, -5000, 0)
        ))
        #expect(!world.sites[0].state.isDiscovered)
    }

    /// The `LocalMap` key flips the view both ways, and does nothing with the map closed.
    @Test @MainActor
    func theLocalMapKeyFlipsTheView() {
        let world = FakeMapWorld(sites: [])
        world.exteriorWorldspace = nil
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.toggleMode()
        #expect(menu.mode == nil)
        menu.open()
        menu.toggleMode()
        #expect(menu.mode == .world)
        menu.toggleMode()
        #expect(menu.mode == .local)
    }

    /// The `PlayerPosition` key keeps the view and puts it back on the player.
    @Test @MainActor
    func thePlayerPositionKeyRecentresTheSameView() {
        let world = FakeMapWorld(sites: [])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.recentre()
        #expect(menu.mode == nil)
        menu.open(.world)
        menu.recentre()
        #expect(menu.mode == .world)
    }
}
