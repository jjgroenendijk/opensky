// The map movie over the 3D map view. It follows `MapMenuCoordinator`: it starts when
// the map opens, draws each shown marker where the map camera sees it, marks the
// selected one, and hands the movie's button calls back to the map.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface
import OpenSkyWorldInterface

/// What the map movie needs from the app.
public protocol MapMovieWorld: SWFLayerWorld {
    var gameDateText: String? { get }
    /// Where the map camera sees `point`, 0 to 1 with y down; nil when off screen.
    func mapScreenPoint(_ point: SIMD3<Float>) -> SIMD2<Float>?
}

public final class MapMenuMovieScreen {
    public let map: MapMenuCoordinator
    /// Opens the journal when the movie's journal button is pressed.
    public var onJournal: (() -> Void)?
    private weak var world: (any MapMovieWorld)?
    private let movie: MenuMovieDriver<MapMovieEvent>
    private var isShown = false
    private var wasCovered = false
    private var sites: [MapMarkerSite] = []
    /// The custom marker the movie holds after the sites, so a change rebuilds the list.
    private var shownPlayerMarker: SIMD3<Float>?
    /// The site whose text the movie holds, so the text is written once per selection.
    private var describedSite: ReferenceKey?
    /// The local map title the movie shows; nil while it shows the world map.
    private var shownTitle: LocalMapTitle?

    public init(
        map: MapMenuCoordinator,
        movies: (any MenuMovieLoading)? = nil,
        hud: (any MenuLayerOwner)? = nil,
        world: (any MapMovieWorld)? = nil
    ) {
        self.map = map
        self.world = world
        movie = MenuMovieDriver(movies: movies, hud: hud, label: "map movie") { [weak world] in
            world?.renderer
        }
    }

    public func tick(now: Double) {
        if map.isOpen != isShown {
            if map.isOpen {
                show()
            } else {
                hide()
            }
        }
        guard isShown else { return }
        // A box over the map draws its own movie; the map movie starts again after it.
        if map.isCovered {
            wasCovered = true
            return
        }
        if wasCovered {
            wasCovered = false
            hide()
            show()
        }
        for event in movie.tick(now: now) where isShown {
            handle(event)
        }
        movie.publish { [self] in refresh($0) }
    }

    /// The cursor moves the map, and the movie's markers and buttons take its click.
    public func route(_ event: MenuPointerEvent) {
        guard map.isOpen else { return }
        map.route(event)
        movie.route(event)
    }

    private func show() {
        isShown = true
        sites = MapMarkerRules.shown(map.world?.mapMarkerSites() ?? [], around: .zero)
        shownPlayerMarker = map.playerMarker?.position
        let markers = movieMarkers()
        let date = world?.gameDateText ?? ""
        movie.start(MenuMovie(
            path: MapMenuMovieBridge.moviePath,
            prepare: { [weak self] runtime in
                MapMenuMovieBridge.prepare(runtime: runtime) { self?.movie.post($0) }
            },
            activate: { runtime in
                MapMenuMovieBridge.activate(date: date, runtime: runtime)
                MapMenuMovieBridge.create(markers, runtime: runtime)
            }
        ), while: { [weak self] in self?.isShown == true })
    }

    private func hide() {
        isShown = false
        wasCovered = false
        sites = []
        shownPlayerMarker = nil
        describedSite = nil
        shownTitle = nil
        movie.stop()
    }

    /// The sites, then the custom marker when one is placed, then the player's position.
    private func movieMarkers() -> [MapMovieMarker] {
        var markers = sites.map {
            MapMovieMarker(
                name: $0.name, iconType: Int($0.iconType), isUndiscovered: !$0.state.isDiscovered
            )
        }
        if shownPlayerMarker != nil {
            markers.append(MapMovieMarker(
                name: map.playerMarkerName, iconType: MapMenuMovieBridge.playerSetIconType,
                isUndiscovered: false
            ))
        }
        let label = map.world?.playerMarkerTexts[.currentLocation]
            ?? PlayerMarkerText.currentLocation.fallback
        return markers + [MapMovieMarker(
            name: label, iconType: MapMenuMovieBridge.currentLocationIconType,
            isUndiscovered: false
        )]
    }

    /// Both views share one movie, so a toggle shows or hides the local map's part.
    func refreshLocalTitle(_ runtime: SWFMovieRuntime) {
        let title = map.mode == .local ? map.world?.localMapTitle : nil
        guard title != shownTitle else { return }
        shownTitle = title
        guard let title else {
            MapMenuMovieBridge.hideLocalMap(runtime: runtime)
            return
        }
        MapMenuMovieBridge.showLocalMap(
            name: title.name, cleared: title.isCleared ? map.world?.clearedText : nil,
            runtime: runtime
        )
    }

    private func refresh(_ runtime: SWFMovieRuntime) {
        refreshLocalTitle(runtime)
        let placed = map.playerMarker?.position
        if placed != shownPlayerMarker {
            shownPlayerMarker = placed
            MapMenuMovieBridge.create(movieMarkers(), runtime: runtime)
        }
        let here = map.mode == .world ? map.world?.mapPlayerPosition : map.world?.playerPosition
        let points = (sites.map(\.position) + (placed.map { [$0] } ?? []))
            .map { world?.mapScreenPoint($0) } + [here.flatMap { world?.mapScreenPoint($0) }]
        let selected = sites.firstIndex { $0.key == map.selected?.key }
        if let selected, sites[selected].key != describedSite {
            describedSite = sites[selected].key
            MapMenuMovieBridge.describe(
                sites[selected].name, line: clearedLine(of: sites[selected]), runtime: runtime
            )
        }
        MapMenuMovieBridge.refresh(points, selected: selected, runtime: runtime)
    }

    /// `sCleared` under the name of a location that was cleared, on the world map only.
    func clearedLine(of site: MapMarkerSite) -> String? {
        guard site.wasCleared, map.mode == .world else { return nil }
        return map.world?.clearedText ?? WorldNoticeText.cleared.fallback
    }

    func handle(_ event: MapMovieEvent) {
        switch event {
        case let .marker(index):
            if index == sites.count, shownPlayerMarker != nil {
                map.placePlayerMarker()
                return
            }
            // The player's own marker is the last one and does nothing when clicked.
            guard sites.indices.contains(index), map.select(key: sites[index].key) else { return }
            map.travelToSelected()
        case .click:
            guard case .site? = map.pointedTarget else { return }
            movie.publish { MapMenuMovieBridge.clickSelected(runtime: $0) }
        case .toggleLocalMap:
            map.toggleMode()
        case .playerLocation:
            map.recentre()
        case .journal:
            map.close()
            onJournal?()
        }
    }
}
