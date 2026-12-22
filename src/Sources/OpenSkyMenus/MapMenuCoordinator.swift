// The world map and local map: marker discovery as the player walks, the map
// camera, quest targets, the local map fog, and fast travel. The rules live in
// `MapMarkerRules`, `WorldMapCamera`, and `FastTravelRule`. See
// docs/skyrim/ui/world-map.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyRenderCore
public import OpenSkyScriptingInterface
public import OpenSkyWorldInterface
import simd

/// The local map's title: the interior's name, or the name of the location outdoors.
nonisolated public struct LocalMapTitle: Equatable, Sendable {
    /// Empty when the place has no name.
    public let name: String
    /// The place's location is clearable and was cleared once.
    public let isCleared: Bool

    public init(name: String, isCleared: Bool) {
        self.name = name
        self.isCleared = isCleared
    }
}

/// What the map reads from and does to the running game.
public protocol MapMenuWorld: MenuFadeOverlay {
    var menuInputConsumer: (any MenuInputConsumer)? { get }
    var playerPosition: SIMD3<Float>? { get }
    var playerCell: CellSceneLocation? { get }
    /// The current worldspace's markers, with their saved states.
    func mapMarkerSites() -> [MapMarkerSite]
    func storeMarkerState(_ state: MapMarkerState, for key: ReferenceKey)
    var mapSettings: MenuMapSettings { get }
    /// Nil without map data.
    var worldMapLimits: WorldMapLimits? { get }
    /// The exterior worldspace the player stands in; nil inside an interior.
    var exteriorWorldspace: String? { get }
    /// Where the player stood just before they last moved from outside into an interior.
    var lastExteriorPlace: LastExteriorPlace? { get set }
    /// The player marker on the world map, in the map worldspace; nil when none is known.
    var mapPlayerPosition: SIMD3<Float>? { get }
    /// Points the view from `eye` at `lookAt`, without perspective when
    /// `orthographicWidth` gives the view's width.
    func setMapView(eye: SIMD3<Float>, lookAt: SIMD3<Float>, orthographicWidth: Float?)
    /// The box the local map shows: the loaded land, or the fixed bodies of an interior,
    /// grown on each side. Nil before anything loaded.
    var localMapBounds: (min: SIMD3<Float>, max: SIMD3<Float>)? { get }
    func clearMapView()
    /// Loads the cloud model of the map the player sees, in place of the held one. Indoors
    /// that is the map of the last exterior worldspace. False when the session cannot tell it
    /// yet.
    func loadMapClouds() -> Bool
    var localMapFog: LocalMapFogState { get set }
    /// The local map's turn, in radians clockwise: the interior's `NorthMarker` heading,
    /// or the worldspace's north outdoors. Zero keeps north up.
    var localMapNorth: Float { get }
    /// The local map's look and fog for the renderer; nil when the local map is closed.
    func setLocalMapLook(_ look: LocalMapLook?)
    func showNotification(_ text: String)
    func showWorldNotice(_ notice: WorldNotice)
    /// Plays the discovery music for a marker of `TNAM` type `markerType`.
    func playDiscoveryMusic(markerType: UInt8)
    /// Counts one misc stat for the journal's Stats page.
    func incrementStat(_ name: String)
    var fastTravelContext: FastTravelContext { get }
    /// Moves the player to the marker and the clock forward. False when it could not.
    func travel(to marker: MapMarkerSite) -> Bool
    func refusalText(_ refusal: FastTravelRefusal) -> String
    /// The targets of the tracked quests' open objectives.
    var questTargets: [QuestTargetMarker] { get }
    /// Puts the quest markers on the HUD compass.
    func showQuestMarkers(_ targets: [QuestCompassTarget])
    /// Every worldspace with markers, for the inspector.
    var mapMarkerWorldspaces: [MapWorldspaceChoice] { get }
    func mapMarkerSites(in worldspace: ResolvedFormID) -> [MapMarkerSite]
    /// The editor ID of the worldspace the map shows; nil without one.
    var mapWorldspaceName: String? { get }
    var playerSetMarker: PlayerSetMapMarker? { get set }
    var playerMarkerTexts: GameSettingTexts<PlayerMarkerText> { get }
    /// `sCleared`, the line under a cleared location's name.
    var clearedText: String { get }
    /// The title of the local map where the player stands.
    var localMapTitle: LocalMapTitle { get }
    /// Asks in a message box; `answer` gets the picked button's index.
    func ask(_ text: String, buttons: [String], answer: @escaping (Int) -> Void)
    /// Puts the custom marker on the HUD compass; nil takes it off.
    func showPlayerSetMarker(_ position: SIMD3<Float>?)
    /// Puts the map markers near the player on the HUD compass.
    func showCompassLocations(_ locations: [CompassLocation])
}

public final class MapMenuCoordinator {
    public static let identifier = MenuIdentifier.mapMenu
    /// The player must move this far before discovery runs again.
    static let discoveryStep: Float = 128
    /// Exterior local maps show the loaded 5 by 5 cells.
    static let localGrid = 5

    public private(set) var mode: MapMenuMode?
    public private(set) var camera: WorldMapCamera?
    public private(set) var localCamera: LocalMapCamera?
    public private(set) var selected: MapMarkerSite?
    /// `Game.EnableFastTravel`; scripts turn it off during some quests.
    public var fastTravelEnabled = true
    public var lastResult: String? {
        lastOutcome.map { $0.text(refusal: { world?.refusalText($0) ?? $0.rawValue }) }
    }

    var lastOutcome: MapMenuOutcome?
    var inspection = MapMarkerInspection()
    /// The tracked targets, refreshed every `questMarkerFrames` frames.
    public internal(set) var questMarkers: [QuestTargetMarker] = []
    var questMarkerFrame = 0
    public private(set) var discoveredCount = 0
    private var lastDiscoveryPosition: SIMD3<Float>?
    /// The cell and snapped square of the last fog check.
    private var lastFogCheck: (cell: CellSceneLocation, square: SIMD2<Int32>)?
    /// The player's place on the last frame outside, kept once they are inside.
    private var lastOutside: LastExteriorPlace?
    /// A loaded game puts the player inside; until then the player still stands in the place
    /// of the game before.
    private var awaitsLoadedInterior = false
    /// The worldspace whose map clouds are held: `defaultCloudsWorldspace` for a player inside
    /// who was never outside. Nil before the first load.
    private var cloudsWorldspace: String?
    private static let defaultCloudsWorldspace = ""
    /// Whether the local map showed when Cancel or a fast travel last closed the map.
    private var localShowedAtLastClose = false
    /// The map closes once the fade overlay is black; keys wait until then.
    private var isFadingOut = false
    private let menuMode: MenuModeController
    weak let world: (any MapMenuWorld)?

    public init(menuMode: MenuModeController, world: (any MapMenuWorld)? = nil) {
        self.menuMode = menuMode
        self.world = world
    }

    public var isOpen: Bool {
        mode != nil
    }

    /// Open under another menu, such as a question box, which then holds the movie layer.
    public var isCovered: Bool {
        mode != nil && menuMode.topMenu != Self.identifier
    }

    // MARK: - Walking

    /// Discovers markers near the player and clears fog under them.
    public func tick() {
        recordExteriorPlace()
        loadMapCloudsIfDue()
        refreshQuestMarkersIfDue()
        guard mode == nil, let world, let player = world.playerPosition else { return }
        exploreFog(at: player)
        guard world.exteriorWorldspace != nil else { return }
        if let last = lastDiscoveryPosition, simd_distance(last, player) < Self.discoveryStep {
            return
        }
        lastDiscoveryPosition = player
        var sites = world.mapMarkerSites()
        let settings = world.mapSettings
        for change in MapMarkerRules.discover(&sites, player: player, settings: settings) {
            guard
                case let .discovered(key, name) = change,
                let site = sites.first(where: { $0.key == key })
            else { continue }
            world.storeMarkerState(site.state, for: key)
            // A marker without a name is found quietly: no notice and no music.
            if !name.isEmpty {
                world.showWorldNotice(.locationDiscovered(name: name))
                world.playDiscoveryMusic(markerType: site.iconType)
            }
            world.incrementStat("Locations Discovered")
            discoveredCount += 1
        }
        world.showCompassLocations(
            MapMarkerRules.compassLocations(sites, player: player, settings: settings)
        )
    }

    /// The last place outside is kept only when the player moves into an interior, by a
    /// door, a script, or the console (docs/skyrim/ui/world-map.md#the-player-marker).
    private func recordExteriorPlace() {
        guard let world else { return }
        if world.exteriorWorldspace == nil {
            awaitsLoadedInterior = false
        }
        guard !awaitsLoadedInterior else { return }
        if let worldspace = world.exteriorWorldspace, let position = world.playerPosition {
            lastOutside = LastExteriorPlace(worldspace: worldspace, position: position)
        } else if let outside = lastOutside {
            world.lastExteriorPlace = outside
            lastOutside = nil
        }
    }

    /// A loaded game brings its own last place outside, so the one of the game before goes.
    public func gameLoaded(indoors: Bool) {
        lastOutside = nil
        awaitsLoadedInterior = indoors
    }

    /// The clouds load when the player is put into any cell, and stay until another
    /// worldspace takes over (docs/skyrim/ui/world-map.md#map-clouds).
    private func loadMapCloudsIfDue() {
        guard let world, world.playerCell != nil else { return }
        let worldspace = world.exteriorWorldspace ?? world.lastExteriorPlace?.worldspace
            ?? Self.defaultCloudsWorldspace
        if cloudsWorldspace != worldspace, world.loadMapClouds() {
            cloudsWorldspace = worldspace
        }
    }

    /// Runs only when the player's snapped square or cell changes.
    private func exploreFog(at player: SIMD3<Float>) {
        guard let world, let cell = world.playerCell else { return }
        let point = SIMD2(player.x, player.y)
        let square = LocalMapFogRule.snapped(point)
        if let last = lastFogCheck, last.cell == cell, last.square == square { return }
        lastFogCheck = (cell, square)
        var interior: FormID?
        if case let .interior(formID) = cell { interior = formID }
        var fog = world.localMapFog
        var changed = false
        let units = LocalMapFogRule.units(
            around: point, interior: interior, turnedNorth: world.localMapNorth != 0
        )
        for unit in units where fog.reveal(unit, around: point) {
            changed = true
        }
        if changed {
            world.localMapFog = fog
        }
    }

    // MARK: - Scripts

    /// Forgets every explored square, so the local map shows fog again.
    func resetFog() {
        world?.localMapFog = LocalMapFogState()
        lastFogCheck = nil
        lastOutcome = .fogReset
    }

    // MARK: - Menu

    /// Opened for the player, the map shows the local map inside an interior, and outside
    /// when the local map showed at the last close by Cancel or a fast travel; else the
    /// world map. The toggle asks for either. The world map needs map data. Its camera starts on
    /// `focus`, else on the player marker, else at the map centre.
    @discardableResult
    public func open(_ requested: MapMenuMode? = nil, focus: SIMD3<Float>? = nil) -> Bool {
        guard show(requested, focus: focus), let world else { return false }
        world.cutFadeOverlayToBlack()
        world.fadeOverlayFromBlack(
            hold: FadeOverlayTimes.mapOpenHold,
            length: FadeOverlayTimes.mapOpen
        )
        return true
    }

    /// Opens the map without the fade, for a switch between the two views.
    private func show(_ requested: MapMenuMode?, focus: SIMD3<Float>?) -> Bool {
        guard mode == nil, !isFadingOut, let world, world.playerPosition != nil else {
            return false
        }
        let indoors = world.exteriorWorldspace == nil
        let reopensLocal = indoors || localShowedAtLastClose
        let wanted = requested ?? (reopensLocal && focus == nil ? .local : .world)
        if wanted == .world, let limits = world.worldMapLimits {
            let start = (focus ?? world.mapPlayerPosition).map { SIMD2($0.x, $0.y) }
            camera = WorldMapCamera(limits: limits, focus: start ?? limits.centre)
            mode = .world
        } else {
            camera = nil
            mode = .local
            localCamera = world.localMapBounds.map { bounds in
                LocalMapCamera(
                    bounds: bounds, interior: indoors,
                    player: world.playerPosition ?? .zero, north: world.localMapNorth
                )
            }
        }
        world.setLocalMapLook(localCamera.map { camera in
            var interior: FormID?
            if indoors, case let .interior(formID) = world.playerCell { interior = formID }
            return LocalMapLook(
                fog: LocalMapFogMesh.grid(world.localMapFog, camera: camera, interior: interior)
            )
        })
        menuMode.inputConsumer = world.menuInputConsumer
        menuMode.present(Self.identifier)
        refreshSelection()
        applyView()
        return true
    }

    public func close() {
        guard mode != nil else { return }
        mode = nil
        camera = nil
        localCamera = nil
        selected = nil
        menuMode.dismiss(Self.identifier)
        world?.setLocalMapLook(nil)
        world?.clearMapView()
    }

    /// The `LocalMap` key and the movie's toggle button: the other view, reopened.
    public func toggleMode() {
        guard let mode else { return }
        close()
        _ = show(mode == .world ? .local : .world, focus: nil)
    }

    /// The `PlayerPosition` key and the movie's Current Location button: the same view,
    /// reopened on the player.
    public func recentre() {
        guard let mode else { return }
        close()
        _ = show(mode, focus: nil)
    }

    public func route(_ event: MenuInputEvent) {
        guard mode != nil, !isFadingOut else { return }
        switch event {
        case let .move(direction): pan(direction)
        case .button(.accept): travelToSelected()
        case .button(.cancel):
            localShowedAtLastClose = mode == .local
            closeBehindFade { [weak self] in
                self?.world?.fadeOverlayFromBlack(hold: 0, length: FadeOverlayTimes.mapCloseIn)
            }
        case let .pointer(deltaX, deltaY): panBy(SIMD2(deltaX, -deltaY) * 0.002)
        case .button(.xButton), .button(.yButton), .button(.leftEquip), .release, .activate:
            return
        }
    }

    public func travelToSelected() {
        guard let world, let target = selected else { return }
        var context = world.fastTravelContext
        context.enabledByScripts = fastTravelEnabled && context.enabledByScripts
        context.destinationCanTravelTo = target.state.canTravelTo
        if let refusal = FastTravelRule.refusal(context) {
            if refusal == .undiscovered {
                offerMarker(on: target)
                return
            }
            lastOutcome = .travelRefused(refusal)
            world.showNotification(lastResult ?? "")
            return
        }
        localShowedAtLastClose = mode == .local
        closeBehindFade(length: FadeOverlayTimes.fastTravel) { [weak self] in
            guard let self, let world = self.world else { return }
            lastOutcome = world.travel(to: target) ? .travelled(target.name) : .travelFailed
        }
    }

    /// Fades the overlay to black, then closes the map and runs `then`.
    private func closeBehindFade(
        length: Float = FadeOverlayTimes.mapCloseOut, then: @escaping @MainActor () -> Void
    ) {
        guard !isFadingOut, let world else { return }
        isFadingOut = true
        world.fadeOverlayToBlack(length: length) { [weak self] in
            guard let self else { return }
            isFadingOut = false
            close()
            then()
        }
    }

    /// Selects a marker by reference, for `Game.FastTravel`.
    @discardableResult
    public func select(key: ReferenceKey) -> Bool {
        guard let site = world?.mapMarkerSites().first(where: { $0.key == key }) else {
            return false
        }
        selected = site
        return true
    }

    public var snapshot: MapMenuSnapshot {
        MapMenuSnapshot(
            selected: selected?.name,
            cameraHeight: camera?.height,
            questTargets: questMarkerLines,
            lastResult: lastResult,
            inspectedMarker: inspectedMarkerLine,
            playerMarker: playerMarkerLine
        )
    }
}

// MARK: - View

extension MapMenuCoordinator {
    /// Zoom input: wheel steps, or a gamepad's zoom value for this frame. Positive zooms
    /// in. The local map moves its zoom by the mouse or gamepad zoom speed per step; the
    /// world map's step is a rate, so it takes the frame time.
    public func zoom(
        steps: Float, gamepad: Bool, frameTime: Float = MapMenuCoordinator.wheelFrameTime
    ) {
        guard mode != nil, steps != 0 else { return }
        let local = gamepad ? LocalMapCamera.gamepadZoomSpeed : LocalMapCamera.mouseZoomSpeed
        localCamera?.zoom(by: steps * local)
        let rate = WorldMapCamera.zoomRate(gamepad: gamepad)
        camera?.zoom(by: steps * rate * min(frameTime, Self.longestFrame))
        refreshSelection()
        applyView()
    }

    /// A wheel event carries no frame time, so it takes a 60 fps frame. The game caps the
    /// map's frame time at 0.033 s.
    public static let wheelFrameTime: Float = 1 / 60
    static let longestFrame: Float = 0.033

    private func pan(_ direction: MenuInputEvent.Direction) {
        let step: SIMD2<Float> = switch direction {
        case .up: SIMD2(0, 1)
        case .down: SIMD2(0, -1)
        case .left: SIMD2(-1, 0)
        case .right: SIMD2(1, 0)
        }
        panBy(step * 0.1)
    }

    /// `fraction` of the view height, so a pan feels the same at every zoom.
    private func panBy(_ fraction: SIMD2<Float>) {
        if var local = localCamera {
            local.pan(by: fraction * local.width)
            localCamera = local
            refreshSelection()
            applyView()
            return
        }
        guard var camera else { return }
        camera.pan(by: fraction * camera.limits.maxHeight)
        self.camera = camera
        refreshSelection()
        applyView()
    }

    /// The marker nearest the map center, like the vanilla cursor.
    private func refreshSelection() {
        guard let world else { return }
        let center = camera.map { SIMD3($0.focus.x, $0.focus.y, 0) }
            ?? localCamera.map { SIMD3($0.centre.x, $0.centre.y, 0) }
            ?? world.playerPosition ?? .zero
        let flat = { (site: MapMarkerSite) in SIMD3(site.position.x, site.position.y, 0) }
        selected = MapMarkerRules.shown(world.mapMarkerSites(), around: center).min {
            simd_distance_squared(flat($0), center) < simd_distance_squared(flat($1), center)
        }
    }

    private func applyView() {
        guard let world else { return }
        if let camera {
            world.setMapView(
                eye: camera.eye, lookAt: SIMD3(camera.focus.x, camera.focus.y, 0),
                orthographicWidth: nil
            )
        } else if let local = localCamera {
            // A thousandth behind straight down, so the view's up is the turned north.
            let behind = local.up * (local.eye.z - local.top) / 1000
            world.setMapView(
                eye: local.eye - SIMD3(behind, 0), lookAt: SIMD3(
                    local.centre.x,
                    local.centre.y,
                    local.top
                ),
                orthographicWidth: local.width
            )
        } else if let player = world.playerPosition {
            let height = Float(Self.localGrid) * LocalMapFogState.unitSize
            world.setMapView(
                eye: player + SIMD3(0, -1, height), lookAt: player, orthographicWidth: nil
            )
        }
    }
}

// MARK: - Script markers

extension MapMenuCoordinator {
    public func addToMap(_ key: ReferenceKey, allowFastTravel: Bool) {
        guard let world, let site = world.mapMarkerSites().first(where: { $0.key == key }) else {
            return
        }
        world.storeMarkerState(
            MapMarkerRules.addToMap(site.state, allowFastTravel: allowFastTravel), for: key
        )
    }

    /// Shows, discovers, and opens travel to every marker, for testing travel.
    func revealAll() {
        guard let world else { return }
        let open = MapMarkerState(isVisible: true, isDiscovered: true, canTravelTo: true)
        let sites = world.mapMarkerSites().filter {
            !($0.state.isVisible && $0.state.isDiscovered && $0.state.canTravelTo)
        }
        for site in sites {
            world.storeMarkerState(open, for: site.key)
        }
        lastOutcome = .markersRevealed(sites.count)
    }

    public func isVisible(_ key: ReferenceKey) -> Bool {
        world?.mapMarkerSites().first { $0.key == key }?.state.isVisible ?? false
    }

    /// Shown on the map and open for fast travel, which is what `CanFastTravelToMarker` reads.
    public func canTravel(to key: ReferenceKey) -> Bool {
        guard let state = world?.mapMarkerSites().first(where: { $0.key == key })?.state else {
            return false
        }
        return state.isVisible && state.canTravelTo
    }
}
