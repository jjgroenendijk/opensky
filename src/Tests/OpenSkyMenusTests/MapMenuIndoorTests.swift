// Which view the map opens on: indoors the local map first, the world map on the player
// marker, the last place outside, and outside the view Cancel last closed on.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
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

    /// With loaded bounds the local map looks straight down without perspective, opens on
    /// the player, and zooms and pans within the bounds.
    @Test @MainActor
    func theLocalMapLooksDownOnTheBounds() {
        let world = FakeMapWorld(sites: [])
        world.exteriorWorldspace = nil
        world.playerPosition = SIMD3(0, 0, 50)
        world.localMapBounds = (min: SIMD3(-3000, -3000, 0), max: SIMD3(3000, 3000, 400))
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open()
        #expect(menu.localCamera?.minimum == SIMD2(-3000, -3000))
        #expect(world.viewWidth == 5000)
        #expect(world.view?.lookAt == SIMD3(0, 0, 400))
        #expect(world.view?.eye == SIMD3(0, -80.1, 80500))
        menu.zoom(steps: 10, gamepad: false)
        #expect(world.viewWidth == 4000)
        menu.route(.move(.right))
        #expect(menu.localCamera?.centre == SIMD2(400, 0))
        menu.route(MenuPointerEvent(.pressed, location: .zero, viewSize: SIMD2(800, 600)))
        menu.route(.pointer(deltaX: 0, deltaY: -1_000_000))
        #expect(menu.localCamera?.centre.y == 1875)
        menu.close()
        #expect(menu.localCamera == nil)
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

    /// The player still stands outside for a while after a game that was saved inside loads.
    @Test @MainActor
    func aLoadedGameKeepsItsOwnLastPlaceOutside() {
        let world = FakeMapWorld(sites: [])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        let saved = LastExteriorPlace(worldspace: "DLC2SolstheimWorld", position: .one)
        world.lastExteriorPlace = saved
        menu.gameLoaded(indoors: true)
        menu.tick()
        world.exteriorWorldspace = nil
        menu.tick()
        #expect(world.lastExteriorPlace == saved)
        world.exteriorWorldspace = "Tamriel"
        menu.tick()
        world.exteriorWorldspace = nil
        menu.tick()
        #expect(world.lastExteriorPlace?.worldspace == "Tamriel")
    }

    /// A worldspace's map clouds load once, and an interior keeps them.
    @Test @MainActor
    func theCloudsLoadOnceForEachWorldspace() {
        let world = FakeMapWorld(sites: [])
        world.canLoadClouds = false
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        world.canLoadClouds = true
        menu.tick()
        menu.tick()
        #expect(world.cloudLoads == ["Tamriel"])
        world.exteriorWorldspace = nil
        menu.tick()
        world.exteriorWorldspace = "Tamriel"
        menu.tick()
        world.exteriorWorldspace = "DLC2SolstheimWorld"
        menu.tick()
        #expect(world.cloudLoads == ["Tamriel", "DLC2SolstheimWorld"])
    }

    /// A game that starts or loads inside has its clouds too, once the player is in a cell.
    @Test @MainActor
    func theCloudsLoadIndoorsToo() {
        let world = FakeMapWorld(sites: [])
        world.exteriorWorldspace = nil
        world.playerCell = nil
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        #expect(world.cloudLoads.isEmpty)
        world.playerCell = .interior(FormID(0x50))
        menu.tick()
        menu.tick()
        #expect(world.cloudLoads == [nil])
        world.lastExteriorPlace = LastExteriorPlace(
            worldspace: "DLC2SolstheimWorld", position: .zero
        )
        menu.tick()
        menu.tick()
        #expect(world.cloudLoads == [nil, nil], "a loaded game names its own worldspace")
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

    /// Outside, the map reopens on the local map when Cancel closed it there. A close on
    /// the world map, or an open for a reference, shows the world map.
    @Test @MainActor
    func outsideTheMapReopensOnTheLocalMapItClosedOn() {
        let world = FakeMapWorld(sites: [])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open()
        #expect(menu.mode == .world)
        menu.toggleMode()
        menu.route(.button(.cancel))
        menu.open()
        #expect(menu.mode == .local)
        menu.close()
        menu.open(focus: SIMD3(100, 200, 0))
        #expect(menu.mode == .world)
        menu.route(.button(.cancel))
        menu.open()
        #expect(menu.mode == .world)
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
