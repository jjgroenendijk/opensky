// The open map's camera frame by frame: keys, the cursor, the mouse, and the land under it.

import OpenSkyFormatsCore
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct MapMenuViewTests {
    private let world = FakeMapWorld(sites: [])
    private let menuMode = MenuModeController()

    private func openMap() -> MapMenuCoordinator {
        let menu = MapMenuCoordinator(menuMode: menuMode, world: world)
        menu.open(.world)
        menu.advanceView(now: 10)
        return menu
    }

    @Test func aHeldKeyPansUntilItComesUp() throws {
        let menu = openMap()
        menu.route(.move(.up))
        menu.advanceView(now: 10.1)
        menu.advanceView(now: 10.2)
        let camera = try #require(menu.camera)
        #expect(abs(camera.focus.y - 2 * 0.02 * camera.panSpeed) < 1)
        #expect(world.view?.eye == camera.eye)
        menu.route(.release(.up))
        menu.advanceView(now: 10.3)
        #expect(menu.camera == camera)
    }

    @Test func theCameraFollowsTheLandUnderIt() {
        let height = openMap().camera?.height ?? 0
        #expect(height > 0)
        world.land = 9000
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(.world)
        menu.advanceView(now: 10)
        menu.advanceView(now: 10.02)
        #expect(menu.camera?.ground == 9000, "the first height counts as it is")
        #expect(abs((menu.camera?.height ?? 0) - height - 9000) < 0.1)
        world.land = 9100
        menu.advanceView(now: 10.04)
        #expect((menu.camera?.ground ?? 0) > 9000)
        #expect((menu.camera?.ground ?? 0) < 9100)
        #expect(abs((menu.camera?.height ?? 0) - height - 9000) < 0.1)
    }

    @Test func theMouseTurnsTheMapWithTheButtonAndPansItAtTheEdge() {
        let menu = openMap()
        menu.route(.pointer(deltaX: 100, deltaY: 0))
        menu.advanceView(now: 10.01)
        #expect(menu.camera?.yaw == 0)
        menu.holdTurn(true)
        menu.route(.pointer(deltaX: 100, deltaY: 0))
        menu.advanceView(now: 10.02)
        #expect(abs((menu.camera?.yaw ?? 0) - 4.3) < 1e-3)
        menu.holdTurn(false)
        menu.route(MenuPointerEvent(
            .moved, location: SIMD2(800, 300), viewSize: SIMD2(800, 600)
        ))
        menu.advanceView(now: 10.03)
        #expect((menu.camera?.focus.x ?? 0) > 0)
        let before = menu.camera?.yaw ?? 0
        menu.turn(yaw: -before, pitch: 0)
        #expect(menu.camera?.yaw == 0)
        menu.steer(SIMD2(1, 0))
        menu.advanceView(now: 10.04)
        #expect((menu.camera?.yaw ?? 0) > 0.5)
    }

    @Test func theLandFollowsADraggingFinger() throws {
        let menu = openMap()
        let before = try #require(menu.camera)
        menu.drag(by: SIMD2(0.1, 0))
        let right = try #require(menu.camera)
        #expect(right.focus.x < before.focus.x)
        #expect(abs(right.focus.y - before.focus.y) < 0.01)
        menu.drag(by: SIMD2(-0.1, 0.1))
        #expect(abs((menu.camera?.focus.x ?? 0) - before.focus.x) < 0.01)
        #expect((menu.camera?.focus.y ?? 0) > before.focus.y)
    }

    @Test func theLeftStickMovesTheCursorOfTheWorldMapOnly() {
        let menu = openMap()
        #expect(menu.pushCursor(SIMD2(1, 0), aspectRatio: 1.6) == true)
        menu.advanceView(now: 10.1)
        #expect(abs((menu.steeredCursor?.x ?? 0) - 0.10417) < 1e-3)
        #expect(menu.pushCursor(SIMD2(0.2, 0), aspectRatio: 1.6) == true, "in the dead zone")
        menu.advanceView(now: 10.2)
        #expect(menu.steeredCursor == nil)
        menu.toggleMode()
        #expect(menu.mode == .local)
        #expect(menu.pushCursor(SIMD2(1, 0), aspectRatio: 1.6) == false)
    }

    @Test func aBoxOverTheMapStopsItsInputs() {
        let menu = openMap()
        menu.route(.move(.right))
        menuMode.present(.messageBoxMenu)
        menu.advanceView(now: 11)
        menuMode.dismiss(.messageBoxMenu)
        menu.advanceView(now: 12)
        #expect(menu.camera?.focus == .zero)
    }

    @Test func onlyAHeldButtonDragsTheLocalMap() {
        world.exteriorWorldspace = nil
        world.localMapBounds = (min: SIMD3(-3000, -3000, 0), max: SIMD3(3000, 3000, 400))
        let menu = MapMenuCoordinator(menuMode: menuMode, world: world)
        menu.open()
        menu.route(.pointer(deltaX: 50, deltaY: 0))
        #expect(menu.localCamera?.centre.x == 0)
        let point = { MenuPointerEvent($0, location: SIMD2(400, 300), viewSize: SIMD2(800, 600)) }
        menu.route(point(.pressed))
        menu.route(.pointer(deltaX: 50, deltaY: 0))
        let dragged = menu.localCamera?.centre.x ?? 0
        #expect(dragged > 0)
        menu.route(point(.released))
        menu.route(.pointer(deltaX: 50, deltaY: 0))
        #expect(menu.localCamera?.centre.x == dragged)
        menu.turn(yaw: 10, pitch: 0)
        #expect(menu.camera == nil)
    }

    /// The cursor picks the marker under it, and only a click on that marker travels.
    @Test func theCursorPicksTheMarkerUnderIt() throws {
        world.sites = [
            MapMenuCoordinatorTests.site(1, "Riverwood", at: 0),
            MapMenuCoordinatorTests.site(2, "Whiterun", at: 40000)
        ]
        for index in world.sites.indices {
            world.sites[index].state.isVisible = true
        }
        let menu = openMap()
        #expect(menu.selected?.name == "Riverwood")
        let camera = try #require(menu.camera)
        let lens = MapLens(fieldOfView: world.mapFieldOfView, aspectRatio: 2)
        let share = try #require((1 ... 80).map { Float($0) / 100 }.min { first, second in
            let reach = { (x: Float) in
                abs((camera.place(under: SIMD2(x, 0), lens: lens)?.x ?? .infinity) - 40000)
            }
            return reach(first) < reach(second)
        })
        menu.route(MenuPointerEvent(
            .moved, location: SIMD2(400 + share * 399, 200), viewSize: SIMD2(800, 400)
        ))
        #expect(menu.selected?.name == "Whiterun")
        #expect(menu.pointedTarget?.position.x == 40000)
        menu.route(MenuPointerEvent(
            .moved, location: SIMD2(400, 380), viewSize: SIMD2(800, 400)
        ))
        guard case .ground? = menu.pointedTarget else {
            Issue.record("no marker lies under the cursor")
            return
        }
        MapMenuMovieScreen(map: menu).handle(.click)
        #expect(world.travelled.isEmpty)
    }

    @Test func theCursorPointsAtAPlaceOnTheLocalMap() {
        world.localMapBounds = (min: SIMD3(-3000, -3000, 0), max: SIMD3(3000, 3000, 400))
        let menu = MapMenuCoordinator(menuMode: menuMode, world: world)
        menu.open(.local)
        #expect(menu.pointedPlace == menu.localCamera?.centre)
        menu.route(MenuPointerEvent(
            .moved, location: SIMD2(600, 300), viewSize: SIMD2(800, 600)
        ))
        let centre = menu.localCamera?.centre.x ?? 0
        #expect((menu.pointedPlace?.x ?? 0) > centre)
        menu.close()
        #expect(menu.pointedPlace == nil)
        #expect(menu.pointedTarget == nil)
    }

    @Test func theMovieScreenHandsTheCursorToTheOpenMap() {
        let menu = openMap()
        let screen = MapMenuMovieScreen(map: menu)
        let edge = MenuPointerEvent(.moved, location: SIMD2(0, 300), viewSize: SIMD2(800, 600))
        screen.route(edge)
        let safeZone: Float = 15 / 640
        #expect(abs(menu.viewInput.cursor.x + 1 - safeZone) < 1e-5, "it stops at the safe zone")
        menu.close()
        menu.viewInput = WorldMapInput()
        screen.route(edge)
        #expect(menu.viewInput.cursor.x == 0)
    }
}
