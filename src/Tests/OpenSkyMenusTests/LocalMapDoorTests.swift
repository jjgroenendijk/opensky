// The door markers of the local map: the fog points, the hide planes, the bounds, the marker
// the movie gets, and which one the cursor selects.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyWorldInterface
import Testing

struct LocalMapDoorTests {
    private static func key(_ id: UInt32) -> ReferenceKey {
        ReferenceKey(resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: id))
    }

    private static func door(
        _ x: Float, _ y: Float, id: UInt32 = 1, name: String = "Inn"
    ) -> LocalMapDoor {
        LocalMapDoor(key: key(id), name: name, position: SIMD3(x, y, 0))
    }

    /// The door at x 300, y -10 has the points (256, -256), (512, -256), (256, 0), (512, 0).
    @Test func oneSeenCornerOfTheSquareShowsADoor() {
        let door = Self.door(300, -10)
        let row = LocalMapFogUnit(cell: .exterior(CellCoordinate(x: 0, y: 0)))
        func shown(column: Int) -> Bool {
            var words = SIMD4<UInt64>.zero
            words[0] = 1 << UInt64(column)
            return door.isShown(
                fog: LocalMapFogState(squares: [row: words]), interior: nil, planes: []
            )
        }
        #expect(!shown(column: 0))
        #expect(shown(column: 1))
        #expect(shown(column: 2))
        #expect(!shown(column: 3))
        #expect(!door.isShown(fog: LocalMapFogState(), interior: nil, planes: []))
    }

    @Test func aHidePlaneTurnsWithItsReferenceAndIgnoresTheHeight() {
        let place = PlacedReference.Placement(
            position: SIMD3(1000, 0, 900), rotation: SIMD3(0, 0, .pi / 4)
        )
        let plane = LocalMapHidePlane(placement: place, scale: 2)
        #expect(plane.hides(SIMD2(1000, 700)), "a corner of the turned square")
        #expect(!plane.hides(SIMD2(1500, 500)))
        #expect(!plane.hides(SIMD2(1000, 730)))
        let level = LocalMapHidePlane(
            placement: PlacedReference.Placement(position: .zero, rotation: .zero), scale: 1
        )
        #expect(level.hides(SIMD2(256, -256)))
        #expect(!level.hides(SIMD2(257, 0)))
        let interior = FormID(0x500)
        var fog = LocalMapFogState()
        fog.reveal(LocalMapFogState.unit(at: .zero, interior: interior), around: .zero)
        let door = Self.door(10, 10)
        #expect(door.isShown(fog: fog, interior: interior, planes: []))
        #expect(!door.isShown(fog: fog, interior: interior, planes: [level]))
    }

    @MainActor
    private static func localMap(_ world: FakeMapWorld) -> MapMenuCoordinator {
        world.localMapBounds = (min: SIMD3(-3000, -3000, 0), max: SIMD3(3000, 3000, 400))
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(.local)
        return menu
    }

    @Test @MainActor
    func theLocalMapListsTheDoorsInItsBounds() {
        let world = FakeMapWorld(sites: [])
        world.localMapDoors = [
            Self.door(100, 0, id: 1), Self.door(-900, 0, id: 2, name: "Cellar"),
            Self.door(4000, 0, id: 3)
        ]
        let menu = Self.localMap(world)
        #expect(menu.snapshot.localDoors == ["Inn", "Cellar"])
        #expect(menu.snapshot.selected == "Inn", "the nearest to the cursor")
        menu.travelToSelected()
        #expect(world.travelled.isEmpty)
        menu.toggleMode()
        #expect(menu.mode == .world)
        #expect(menu.localDoors.isEmpty)
        #expect(menu.selectedDoor == nil)
    }

    @Test @MainActor
    func theLocalMapSelectsNoLocationMarker() {
        let state = MapMarkerState(isVisible: true, isDiscovered: true, canTravelTo: true)
        let world = FakeMapWorld(sites: [MapMarkerSite(
            key: Self.key(9), name: "Riverwood", position: SIMD3(0, 50, 0), state: state,
            iconType: 1
        )])
        world.localMapDoors = [Self.door(100, 0)]
        let menu = Self.localMap(world)
        #expect(menu.selected == nil)
        #expect(menu.selectedDoor?.name == "Inn")
        menu.toggleMode()
        #expect(menu.selected?.name == "Riverwood")
        #expect(menu.selectedDoor == nil)
    }

    /// The limit is on the square of the distance, so the reach is 0.173 of the width sideways
    /// and 0.173 of the height up.
    @Test @MainActor
    func aDoorIsSelectedOnlyWithinReachOfTheCursor() {
        let world = FakeMapWorld(sites: [])
        func isSelected(across: Float, along: Float) -> Bool {
            world.localMapDoors = [Self.door(0, 0)]
            let menu = Self.localMap(world)
            menu.viewInput.moveCursor(to: [200, 100], in: [400, 200])
            guard let camera = menu.localCamera else { return false }
            let right = SIMD2(camera.up.y, -camera.up.x)
            let place = camera.centre + right * across * camera.width
                + camera.up * along * camera.width / 2
            menu.close()
            world.localMapDoors = [Self.door(place.x, place.y)]
            menu.open(.local)
            menu.viewInput.moveCursor(to: [200, 100], in: [400, 200])
            menu.refreshSelection()
            return menu.selectedDoor != nil
        }
        #expect(isSelected(across: 0.17, along: 0))
        #expect(!isSelected(across: 0.18, along: 0))
        #expect(isSelected(across: 0, along: 0.17))
        #expect(!isSelected(across: 0, along: 0.18))
    }

    @Test @MainActor
    func theMovieGetsTheDoorIconsAndTheSelectedName() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let map = runtime.runtime.makeObject()
        runtime.root.object.define(.object(map), for: MapMenuMovieBridge.menuName)
        let description = runtime.runtime.makeObject()
        map.assign(.object(description), for: "MarkerDescriptionObj")
        let calls = MenuMovieEventLog<[AS2Value]>()
        for name in ["SetNumMarkers", "SetSelectedMarker"] {
            AS2Runtime.method(runtime.runtime, on: map, name: name) { context in
                calls.append([.string(name)] + context.arguments)
                return .undefined
            }
        }
        AS2Runtime.method(runtime.runtime, on: description, name: "SetDescription") { context in
            calls.append([context.arguments.first ?? .undefined])
            return .undefined
        }
        let world = FakeMapWorld(sites: [])
        world.localMapDoors = [Self.door(-900, 0, id: 1), Self.door(10, 0, id: 2, name: "Hall")]
        world.questTargets = [QuestTargetMarker(
            text: "Go in", anchor: Self.key(2), position: SIMD3(10, 0, 0)
        )]
        let menu = Self.localMap(world)
        menu.refreshQuestMarkers()
        let screen = MapMenuMovieScreen(map: menu)
        #expect(screen.doorMarkers() == [
            MapMovieMarker(name: "Inn", iconType: 61, isUndiscovered: false),
            MapMovieMarker(name: "Hall", iconType: 63, isUndiscovered: false)
        ])
        screen.refresh(runtime)
        screen.refresh(runtime)
        #expect(calls.events == [
            [.string("SetNumMarkers"), .integer(3)], [.string("Hall")],
            [.string("SetSelectedMarker"), .integer(1)],
            [.string("SetSelectedMarker"), .integer(1)]
        ])
        screen.handle(.marker(1))
        #expect(menu.isOpen, "a press on a door does nothing")
    }
}
