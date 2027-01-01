// App side of `MapMenuCoordinator`: the Tamriel markers from the session data,
// their saved states, the view, quest targets, and the fast travel trip.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCamera
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
public import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
public import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MapWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol MapWorldHost: MenuInputConsumer, SendableMetatype {
    var audio: any AudioPort { get }
    var cameraInput: any CameraInputStatePort { get }
    var hud: any HUDPort { get }
    var messages: any MessageCoordinatorPort { get }
    var localizedStringsLoader: (() -> LocalizedStrings)? { get }
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
    var menuRecords: (any MenuRecordsPort)? { get }
    var mountWorld: any MountWorldPort { get }
    var runtimeStateWorld: any RuntimeStateWorldPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Every host a `MapWorldAdapter` part reads, all one object.
public typealias MapWorldHosts = MapQuestsHost & MapRecordsHost & MapTravelContextHost &
    MapTravelHost & MapWorldHost

public final class MapWorldAdapter {
    public let game: any MapWorldHost
    let sites: MapSiteReads
    /// The map camera, so the map movie can place markers where the view sees them.
    public private(set) var mapViewPose: CinematicCameraPose?

    let hosts: any MapWorldHosts
    let questRoutes = QuestRouteCache()

    public func placeName(of reference: ReferenceKey) -> String? {
        sites.placeName(of: reference)
    }

    var calls: HostCalls {
        HostCalls(game: game)
    }

    var mapRecords: MapRecordsAdapter {
        MapRecordsAdapter(game: hosts)
    }

    public var records: MenuRecordData? {
        mapRecords.records
    }

    public var mapWorldspace: Worldspace? {
        mapRecords.mapWorldspace
    }

    public var mapSettings: MenuMapSettings {
        mapRecords.mapSettings
    }

    public var travelContext: MapTravelContextAdapter {
        MapTravelContextAdapter(game: hosts, mapRecords: mapRecords)
    }

    public var travel: MapTravelAdapter {
        MapTravelAdapter(game: hosts, mapRecords: mapRecords)
    }

    public var quests: MapQuestsAdapter {
        MapQuestsAdapter(game: hosts, routes: questRoutes)
    }

    public init(game: some MapWorldHosts) {
        hosts = game
        self.game = game
        sites = MapSiteReads(hosts: game)
    }

    /// `DESC` text lives in the `.dlstrings` table, names in `.strings`.
    public func text(_ value: LString?, kind: StringTable.Kind = .strings) -> String? {
        sites.text(value, kind: kind)
    }

    /// A plugin that overrides a string setting brings its own string table.
    public func text(_ setting: ResolvedGameText) -> String? {
        sites.text(setting)
    }

    /// One feature's string settings, or its fallbacks before the data has loaded.
    public func settingTexts<Key: GameSettingTextKey>(
        _: Key.Type = Key
            .self
    ) -> GameSettingTexts<Key> {
        sites.settingTexts()
    }
}

extension MapWorldAdapter: MapMenuWorld {
    public var menuInputConsumer: (any MenuInputConsumer)? {
        game
    }

    public var playerPosition: SIMD3<Float>? {
        sites.playerPosition
    }

    public var playerCell: CellSceneLocation? {
        calls.playerCell
    }

    public func mapMarkerSites() -> [MapMarkerSite] {
        sites.mapMarkerSites()
    }

    public func playerMarkerSites() -> [MapMarkerSite] {
        calls.exteriorWorldspace.map(sites.mapMarkerSites(inWorldNamed:)) ?? []
    }

    public func isMarkerEnabled(_ key: ReferenceKey) -> Bool {
        sites.isEnabled(key)
    }

    public var mapMarkerWorldspaces: [MapWorldspaceChoice] {
        sites.mapMarkerWorldspaces
    }

    public func mapMarkerSites(in worldspace: ResolvedFormID) -> [MapMarkerSite] {
        sites.mapMarkerSites(in: worldspace)
    }

    public func storeMarkerState(_ state: MapMarkerState, for key: ReferenceKey) {
        calls.storeMarkerState(state, for: key)
    }

    public var worldMapLimits: WorldMapLimits? {
        sites.worldMapLimits
    }

    public func setMapView(eye: SIMD3<Float>, lookAt: SIMD3<Float>, orthographicWidth: Float?) {
        let pose = CinematicCameraPose(
            eye: eye, lookAt: lookAt, avoidsGeometry: false, orthographicWidth: orthographicWidth
        )
        mapViewPose = pose
        calls.setCinematicCamera(pose, mapWorld: mapWorldspace?.editorID)
    }

    public func mapLandHeight(at point: SIMD2<Float>) -> Float? {
        calls.mapLandHeight(at: point, worldspace: mapWorldspace?.editorID)
    }

    public var mapFieldOfView: Float {
        game.gameSession?.sessionFOVYRadians ?? 1
    }

    public var mapLook: MapLook {
        calls.mapLook
    }

    /// Indoors the exterior grid can stay resident; only the interior's own box counts.
    public var localMapBounds: (min: SIMD3<Float>, max: SIMD3<Float>)? {
        calls.localMapBounds
    }

    public func clearMapView() {
        mapViewPose = nil
        calls.setCinematicCamera(nil)
    }

    public var localMapNorth: Float {
        calls.localMapNorth
    }

    public func setLocalMapLook(_ look: LocalMapLook?) {
        calls.setLocalMapLook(look)
    }

    public var localMapFog: LocalMapFogState {
        get { calls.localMapFog }
        set { calls.setLocalMapFog(newValue) }
    }

    public func showNotification(_ text: String) {
        calls.showNotification(text)
    }

    public func showWorldNotice(_ notice: WorldNotice) {
        calls.showWorldNotice(notice)
    }

    public func playDiscoveryMusic(markerType: UInt8) {
        calls.playDiscoveryMusic(markerType: markerType)
    }

    public func incrementStat(_ name: String) {
        calls.incrementStat(name)
    }

    public func showQuestMarkers(_ targets: [QuestCompassTarget]) {
        calls.showQuestMarkers(targets)
    }

    public var mapWorldspaceName: String? {
        mapWorldspace?.editorID
    }

    public var playerSetMarker: PlayerSetMapMarker? {
        get { sites.playerSetMarker }
        set { sites.playerSetMarker = newValue }
    }

    public var playerMarkerTexts: GameSettingTexts<PlayerMarkerText> {
        settingTexts()
    }

    public var clearedText: String {
        let texts: GameSettingTexts<WorldNoticeText> = settingTexts()
        return texts[.cleared]
    }

    public func ask(_ text: String, buttons: [String], answer: @escaping (Int) -> Void) {
        calls.ask(text, buttons: buttons, answer: answer)
    }

    public func showPlayerSetMarker(_ position: SIMD3<Float>?) {
        calls.showPlayerSetMarker(position)
    }

    public func showCompassLocations(_ locations: [CompassLocation]) {
        calls.showCompassLocations(locations)
    }

    public func refusalText(_ refusal: FastTravelRefusal) -> String {
        text(records?.menuTexts[refusal.rawValue]) ?? refusal.rawValue
    }
}

extension MapWorldAdapter: MapWorldPort {}

/// The marker sites and string texts of the map. Marker names and places are fixed for a
/// session, so they resolve once, per map worldspace.
final class MapSiteReads {
    let hosts: any MapWorldHosts
    private var baseSites: [ResolvedFormID: [MapMarkerSite]] = [:]
    private var strings: LocalizedStrings?
    private var placedMarkers: [ReferenceKey: RuntimeReferenceEntry] = [:]
    private var clearableByMarker: [ReferenceKey: ResolvedFormID]?

    init(hosts: any MapWorldHosts) {
        self.hosts = hosts
    }

    var game: any MapWorldHost {
        hosts
    }

    private var records: MenuRecordData? {
        MapRecordsAdapter(game: hosts).records
    }

    private var mapWorldspace: Worldspace? {
        MapRecordsAdapter(game: hosts).mapWorldspace
    }

    /// `DESC` text lives in the `.dlstrings` table, names in `.strings`.
    func text(_ value: LString?, kind: StringTable.Kind = .strings) -> String? {
        loadedStrings?.resolve(value, kind: kind)
    }

    /// A plugin that overrides a string setting brings its own string table.
    func text(_ setting: ResolvedGameText) -> String? {
        loadedStrings?.scoped(to: setting.sourcePlugin).resolve(setting.text)
    }

    /// One feature's string settings, or its fallbacks before the data has loaded.
    func settingTexts<Key: GameSettingTextKey>(
        _: Key.Type = Key
            .self
    ) -> GameSettingTexts<Key> {
        game.menuRecords.map {
            GameSettingTexts<Key>.resolve(store: $0.gameSettings) { [weak self] in self?.text($0) }
        } ?? .vanilla
    }

    private var loadedStrings: LocalizedStrings? {
        if strings == nil {
            strings = game.localizedStringsLoader?()
        }
        return strings
    }

    private func baseSites(in world: ResolvedFormID) -> [MapMarkerSite] {
        if let cached = baseSites[world] {
            return cached
        }
        let name = records?.worldspaceIDs.first { $0.value == world }?.key
        let worldspace = name.flatMap { records?.worldspaces[$0] }
        let sites = (records?.markers.markers(in: world) ?? []).map { entry in
            var site = MapMarkerSite(
                key: ReferenceKey(resolved: entry.reference),
                name: text(entry.name).flatMap { $0.isEmpty ? nil : $0 }
                    ?? placeName(at: entry.position, in: worldspace),
                position: entry.position,
                state: MapMarkerState(record: entry.marker),
                iconType: entry.marker.type?.rawValue ?? 0
            )
            site.revealRadius = entry.revealRadius
            return site
        }
        baseSites[world] = sites
        return sites
    }

    /// An enable parent decides for its children (docs/skyrim/physics/traps.md).
    func isEnabled(_ key: ReferenceKey) -> Bool {
        guard
            let placed = game.streamer.placedRecords,
            let entry = placedMarkers[key] ?? placed.entry(for: key)
        else { return true }
        placedMarkers[key] = entry
        let world = game.worldState
        return EnableParentResolver(
            delta: { world.delta(for: $0) },
            parent: { placed.referenceKey(of: $0).flatMap { placed.entry(for: $0) } }
        ).isEnabled(entry)
    }

    private func withSavedStates(_ sites: [MapMarkerSite]) -> [MapMarkerSite] {
        sites.map { site in
            var site = site
            if let state = game.worldState.component(MapMarkerState.self, for: site.key) {
                site.state = state
            }
            site.wasCleared = wasCleared(marker: site.key)
            return site
        }
    }

    /// "Ever cleared" stays set after the location's bosses come back.
    private func wasCleared(marker: ReferenceKey) -> Bool {
        if clearableByMarker == nil {
            clearableByMarker = game.menuRecords?.locationStore?.clearableLocationsByMarker()
        }
        guard let location = clearableByMarker?[marker] else { return false }
        return wasCleared(location: location)
    }

    func wasCleared(location: ResolvedFormID) -> Bool {
        game.worldState
            .component(ScriptedReferenceState.self, for: ReferenceKey(resolved: location))?
            .flag(ScriptedStateName.everCleared) == true
    }

    var playerPosition: SIMD3<Float>? {
        game.gameSession?.walkController.feetPosition
    }

    func mapMarkerSites() -> [MapMarkerSite] {
        mapWorldspace?.editorID.map(mapMarkerSites(inWorldNamed:)) ?? []
    }

    func mapMarkerSites(inWorldNamed name: String) -> [MapMarkerSite] {
        records?.worldspaceIDs[name].map(mapMarkerSites(in:)) ?? []
    }

    var mapMarkerWorldspaces: [MapWorldspaceChoice] {
        guard let records else { return [] }
        let names = Dictionary(records.worldspaceIDs.map { ($1, $0) }) { first, _ in first }
        return records.markers.countsByWorldspace.keys.map { world in
            let name = names[world]
            return MapWorldspaceChoice(
                formID: world, name: name ?? "\(world.plugin) \(world.objectID)"
            )
        }.sorted { $0.name < $1.name }
    }

    func mapMarkerSites(in worldspace: ResolvedFormID) -> [MapMarkerSite] {
        withSavedStates(baseSites(in: worldspace))
    }

    var worldMapLimits: WorldMapLimits? {
        mapWorldspace?.details.map.map(WorldMapLimits.init(map:))
    }

    var playerSetMarker: PlayerSetMapMarker? {
        get { game.worldState.component(PlayerSetMapMarker.self, for: .player) }
        set {
            if let newValue {
                game.worldState.set(newValue, for: .player)
            } else {
                game.worldState.reset(.playerSetMapMarker, for: .player)
            }
        }
    }
}
