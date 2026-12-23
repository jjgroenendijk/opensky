// The map movie contract on a synthetic `WorldMap` object: marker creation in steps of
// 10, the per-frame `MarkerData` layout, and the movie's calls.

import Foundation
import OpenSkyFormatsSWF
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct MapMenuMovieBridgeTests {
    private static func worldMap(
        _ runtime: SWFMovieRuntime
    ) -> (map: AS2Object, calls: MenuMovieEventLog<String>) {
        let map = runtime.runtime.makeObject()
        runtime.root.object.define(.object(map), for: MapMenuMovieBridge.menuName)
        let calls = MenuMovieEventLog<String>()
        let names = [
            "Init", "SetNumMarkers", "CreateMarkers", "RefreshMarkers", "SetSelectedMarker",
            "ClickSelectedMarker"
        ]
        for name in names {
            AS2Runtime.method(runtime.runtime, on: map, name: name) { _ in
                calls.append(name)
                return .undefined
            }
        }
        return (map, calls)
    }

    private static func markerData(_ map: AS2Object) -> [AS2Value] {
        guard let array = map.lookup("MarkerData")?.property.value.objectValue else { return [] }
        return array.ownPropertyNames.compactMap(Int.init).sorted().compactMap {
            array.lookup(String($0))?.property.value
        }
    }

    @Test func createWritesThreeValuesPerMarkerAndBuildsInSteps() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let (map, calls) = Self.worldMap(runtime)
        let markers = (0 ..< 12).map {
            MapMovieMarker(name: "Place \($0)", iconType: 1, isUndiscovered: $0 > 5)
        }
        MapMenuMovieBridge.create(markers, runtime: runtime)
        #expect(calls.events == ["SetNumMarkers", "CreateMarkers", "CreateMarkers"])
        let data = Self.markerData(map)
        #expect(data.count == 36)
        #expect(data.prefix(3) == [.string("Place 0"), .integer(1), .boolean(false)])
    }

    @Test func aClickGoesToTheSelectedMarker() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let (_, calls) = Self.worldMap(runtime)
        MapMenuMovieBridge.clickSelected(runtime: runtime)
        #expect(calls.events == ["ClickSelectedMarker"])
    }

    @Test func refreshHidesMarkersOffScreenAndSelectsOne() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let (map, calls) = Self.worldMap(runtime)
        MapMenuMovieBridge.refresh([SIMD2(0.25, 0.5), nil], selected: 0, runtime: runtime)
        #expect(calls.events == ["RefreshMarkers", "SetSelectedMarker"])
        #expect(Self.markerData(map) == [
            .boolean(true), .number(0.25), .number(0.5), .number(0),
            .boolean(false), .number(0), .number(0), .number(0)
        ])
    }

    /// The name is the title, and `Cleared` is a line item with no label.
    @Test func theSelectedMarkersTextHasTheClearedLine() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let (map, _) = Self.worldMap(runtime)
        let description = runtime.runtime.makeObject()
        map.assign(.object(description), for: "MarkerDescriptionObj")
        let lines = MenuMovieEventLog<[AS2Value]>()
        AS2Runtime.method(runtime.runtime, on: description, name: "SetDescription") { context in
            let items = context.arguments.last?.objectValue
            let item = items?.lookup("0")?.property.value.objectValue
            let shown = ["Item", "Value"].compactMap { item?.lookup($0)?.property.value }
            lines.append([context.arguments.first ?? .undefined] + shown)
            return .undefined
        }
        MapMenuMovieBridge.describe("Bleak Falls Barrow", line: "Cleared", runtime: runtime)
        MapMenuMovieBridge.describe("Riverwood", line: nil, runtime: runtime)
        #expect(lines.events == [
            [.string("Bleak Falls Barrow"), .string(""), .string("Cleared")],
            [.string("Riverwood")]
        ])
    }

    /// A toggle to the world map hides the local map's part of the one movie.
    @Test func theLocalMapShowsItsTitleAndTheWorldMapHidesIt() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let (map, _) = Self.worldMap(runtime)
        let local = runtime.runtime.makeObject()
        map.assign(.object(local), for: "LocalMapMenu")
        let calls = MenuMovieEventLog<[AS2Value]>()
        for name in ["SetTitle", "Show"] {
            AS2Runtime.method(runtime.runtime, on: local, name: name) { context in
                calls.append([.string(name)] + context.arguments)
                return .undefined
            }
        }
        let world = FakeMapWorld(sites: [])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        let screen = MapMenuMovieScreen(map: menu)
        menu.open(.local)
        screen.refreshLocalTitle(runtime)
        screen.refreshLocalTitle(runtime)
        world.localMapTitle = LocalMapTitle(name: "Riverwood", isCleared: false)
        screen.refreshLocalTitle(runtime)
        menu.close()
        screen.refreshLocalTitle(runtime)
        #expect(calls.events == [
            [.string("SetTitle"), .string("Embershard Mine"), .string("Cleared")],
            [.string("Show"), .boolean(true)],
            [.string("SetTitle"), .string("Riverwood"), .undefined],
            [.string("Show"), .boolean(true)],
            [.string("Show"), .boolean(false)]
        ])
    }

    @Test func theMovieCallsMarkerClickAndItsButtons() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let events = MenuMovieEventLog<MapMovieEvent>()
        MapMenuMovieBridge.prepare(runtime: runtime) { events.append($0) }
        runtime.callHost("MarkerClick", arguments: [.number(3)])
        runtime.callHost("ToggleMapCallback", arguments: [])
        runtime.callHost("OpenJournalCallback", arguments: [])
        runtime.callHost("ClickCallback", arguments: [])
        #expect(events.events == [.marker(3), .toggleLocalMap, .journal, .click])
    }
}
