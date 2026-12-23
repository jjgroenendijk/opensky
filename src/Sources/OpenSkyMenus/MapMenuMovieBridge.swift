// The measured AS2 contract of `Interface\map.swf`. The root's `WorldMap` takes
// `SetNumMarkers(n)`, one `[name, icon, undiscovered]` per marker in `MarkerData`, and
// `CreateMarkers` until all are built, 10 per call. Each frame it takes
// `[shown, x, y, rotation]` per marker on a 0 to 1 stage and `RefreshMarkers`. See
// docs/skyrim/ui/world-map.md#map-movie, and docs/opensky/ui/local-map.md for its title.

import Foundation
import OpenSkyFormatsSWF

/// A call the map movie makes.
nonisolated enum MapMovieEvent: Equatable, Sendable {
    case marker(Int)
    /// A press outside the button bar. The game answers it with a click on the selected marker.
    case click
    case toggleLocalMap
    case journal
    case playerLocation
}

/// One marker as the movie draws it.
nonisolated struct MapMovieMarker: Equatable, Sendable {
    let name: String
    /// Index into the movie's `IconTypes`, which follows the `TNAM` marker types.
    let iconType: Int
    let isUndiscovered: Bool
}

nonisolated enum MapMenuMovieBridge: Sendable {
    static let moviePath = "interface\\map.swf"
    static let menuName = "WorldMap"
    static let markersPerCreate = 10
    /// A door in the movie's `IconTypes`, and a door that a quest leads through.
    static let doorIconType = 61
    static let questDoorIconType = 63
    /// `PlayerSetMarker` in the movie's `IconTypes`, after the 60 `TNAM` types and the
    /// door and quest icons.
    static let playerSetIconType = 65
    /// `YouAreHereMarker`, the last of `IconTypes`. The movie gives the marker of this type
    /// its `YouAreHereMarker` clip once `PlayerLocationMarkerType` names it.
    static let currentLocationIconType = 66
    static let sinkHostFunctions = [
        "PlaySound", "myLog", "SetLocalMapExtents"
    ]

    static func prepare(
        runtime: SWFMovieRuntime,
        onEvent: @escaping @MainActor @Sendable (MapMovieEvent) -> Void
    ) {
        for name in sinkHostFunctions {
            runtime.registerHostFunction(name) { _ in .undefined }
        }
        runtime.registerHostFunction("MarkerClick") { call in
            guard case let .number(index)? = call.arguments.first, index.isFinite else {
                return .undefined
            }
            MainActor.assumeIsolated { onEvent(.marker(Int(index))) }
            return .undefined
        }
        let buttons: [(String, MapMovieEvent)] = [
            ("ToggleMapCallback", .toggleLocalMap), ("OpenJournalCallback", .journal),
            ("CurrentLocationCallback", .playerLocation), ("ClickCallback", .click)
        ]
        for (name, event) in buttons {
            runtime.registerHostFunction(name) { _ in
                MainActor.assumeIsolated { onEvent(event) }
                return .undefined
            }
        }
    }

    /// `Init` registers the movie's callbacks, so `SetDateString` follows it.
    static func activate(date: String, runtime: SWFMovieRuntime) {
        call("Init", runtime: runtime)
        runtime.callMovie(
            "SetPlatform",
            arguments: [.number(SystemMenuMovieBridge.pcPlatform), .boolean(false)]
        )
        runtime.callMovie("SetDateString", arguments: [.string(date)])
    }

    static func create(_ markers: [MapMovieMarker], runtime: SWFMovieRuntime) {
        worldMap(runtime: runtime)?.assign(
            .integer(currentLocationIconType), for: "PlayerLocationMarkerType"
        )
        call("SetNumMarkers", arguments: [.integer(markers.count)], runtime: runtime)
        writeMarkerData(markers.flatMap { marker in
            [
                .string(marker.name), .integer(marker.iconType),
                .boolean(marker.isUndiscovered)
            ]
        }, runtime: runtime)
        for _ in 0 ... markers.count / markersPerCreate {
            call("CreateMarkers", runtime: runtime)
        }
    }

    /// `points` holds each marker's place on the stage, 0 to 1, or nil when off screen.
    static func refresh(
        _ points: [SIMD2<Float>?], selected: Int?, runtime: SWFMovieRuntime
    ) {
        writeMarkerData(points.flatMap { point -> [AS2Value] in
            guard let point else { return [.boolean(false), .number(0), .number(0), .number(0)] }
            return [.boolean(true), .number(Double(point.x)), .number(Double(point.y)), .number(0)]
        }, runtime: runtime)
        call("RefreshMarkers", runtime: runtime)
        call("SetSelectedMarker", arguments: [.integer(selected ?? -1)], runtime: runtime)
    }

    /// Clicks the marker that `refresh` selected, which calls `MarkerClick`.
    static func clickSelected(runtime: SWFMovieRuntime) {
        call("ClickSelectedMarker", runtime: runtime)
    }

    /// The text beside the selected marker: its name, and `line` under it. The movie shows
    /// it on `SetSelectedMarker`. A line item with no `Item` draws its `Value` alone.
    static func describe(_ name: String, line: String?, runtime: SWFMovieRuntime) {
        guard
            let description = worldMap(runtime: runtime)?.lookup("MarkerDescriptionObj")?
                .property.value.objectValue,
            let function = description.lookup("SetDescription")?.property.value.functionValue
        else {
            runtime.runtime.noteMissing("SetDescription")
            return
        }
        let items = line.map { text -> [AS2Value] in
            let item = runtime.runtime.makeObject()
            item.assign(.string(""), for: "Item")
            item.assign(.string(text), for: "Value")
            return [.object(item)]
        } ?? []
        runtime.markDirty()
        AS2Interpreter.invoke(
            in: runtime.runtime,
            .object(function),
            thisValue: .object(description),
            arguments: [.string(name), .object(runtime.runtime.makeArray(items))]
        )
    }

    /// Shows the local map's title over the map, or puts the world map's button bar back.
    /// The clip's placeholder picture and the dark panel behind it stay hidden, because the
    /// renderer draws the local map under the movie.
    static func showLocalMap(name: String, cleared: String?, runtime: SWFMovieRuntime) {
        let clip = runtime.root.child(named: "LocalMapFader")?.child(named: "MapClip")
        for part in clip?.children ?? []
            where part.name == nil || part.name == "LocalMapHolder_mc"
        {
            part.isVisible = false
        }
        callLocalMap(
            "SetTitle", arguments: [.string(name), cleared.map { .string($0) } ?? .undefined],
            runtime: runtime
        )
        callLocalMap("Show", arguments: [.boolean(true)], runtime: runtime)
    }

    static func hideLocalMap(runtime: SWFMovieRuntime) {
        callLocalMap("Show", arguments: [.boolean(false)], runtime: runtime)
    }

    private static func callLocalMap(
        _ name: String, arguments: [AS2Value], runtime: SWFMovieRuntime
    ) {
        guard
            let map = worldMap(runtime: runtime)?.lookup("LocalMapMenu")?
                .property.value.objectValue,
            let function = map.lookup(name)?.property.value.functionValue
        else {
            runtime.runtime.noteMissing(name)
            return
        }
        runtime.markDirty()
        AS2Interpreter.invoke(
            in: runtime.runtime, .object(function), thisValue: .object(map), arguments: arguments
        )
    }

    static func worldMap(runtime: SWFMovieRuntime) -> AS2Object? {
        runtime.root.object.lookup(menuName)?.property.value.objectValue
    }

    private static func writeMarkerData(_ values: [AS2Value], runtime: SWFMovieRuntime) {
        guard let map = worldMap(runtime: runtime) else { return }
        map.assign(.object(runtime.runtime.makeArray(values)), for: "MarkerData")
    }

    private static func call(
        _ name: String, arguments: [AS2Value] = [], runtime: SWFMovieRuntime
    ) {
        guard
            let map = worldMap(runtime: runtime),
            let function = map.lookup(name)?.property.value.functionValue
        else {
            runtime.runtime.noteMissing(name)
            return
        }
        runtime.markDirty()
        AS2Interpreter.invoke(
            in: runtime.runtime,
            .object(function),
            thisValue: .object(map),
            arguments: arguments
        )
    }
}
