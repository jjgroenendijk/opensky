// The map's calls into the session: the HUD, messages, music, the map camera, the
// streamed cell, and the saved map state.

import OpenSkyCamera
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension MapWorldAdapter {
    /// Calls that pass straight through to one of the host's ports.
    @MainActor
    struct HostCalls {
        let game: any MapWorldHost
    }
}

extension MapWorldAdapter.HostCalls {
    var playerCell: CellSceneLocation? {
        game.streamer.currentCellLocation
    }

    var exteriorWorldspace: String? {
        game.streamer.isInterior ? nil : game.streamer.worldspaceEditorID
    }

    /// The land outdoors, or the fixed bodies of a world without landscape. An interior takes
    /// its fixed bodies, grown on each horizontal side.
    var localMapBounds: (min: SIMD3<Float>, max: SIMD3<Float>)? {
        let boxes = game.streamer.areaBounds
        guard game.streamer.isInterior else {
            let bodies = worldFlags.contains(.noLandscape)
            return (bodies ? boxes.fixedBodies : boxes.land).map { ($0.min, $0.max) }
        }
        let margin = SIMD3(SIMD2(repeating: LocalMapCamera.interiorMargin), 0)
        return boxes.fixedBodies.map { ($0.min - margin, $0.max + margin) }
    }

    /// The flags of the exterior the streamer holds.
    private var worldFlags: Worldspace.Flags {
        let name = game.streamer.worldspaceEditorID
        return game.menuRecords?.menuRecords?.worldspaces[name]?.flags ?? []
    }

    /// The map camera is a world map view when it has perspective.
    /// `mapWorld` is the world the map shows, whose LOD then replaces the loaded world.
    func setCinematicCamera(_ pose: CinematicCameraPose?, mapWorld: String? = nil) {
        game.gameSession?.setCinematicCamera(pose)
        let worldMap = pose != nil && pose?.orthographicWidth == nil
        let small = game.menuRecords?.menuRecords?.worldspaces[
            game.streamer.worldspaceEditorID
        ]?.flags.contains(.smallWorld) == true
        game.gameSession?.mapHidesDistantWater = worldMap && small && !game.streamer.isInterior
        game.gameSession?.showsWorldMapSky = worldMap
        game.streamer.showWorldMapLOD(worldMap ? mapWorld : nil)
    }

    /// Land that is loaded counts only in the map's own worldspace.
    func mapLandHeight(at point: SIMD2<Float>, worldspace: String?) -> Float? {
        if let height = game.streamer.worldMapLandHeight(at: point) {
            return height
        }
        guard exteriorWorldspace == worldspace else { return nil }
        return game.streamer.collision.landHeight(at: point)
    }

    var mapLook: MapLook {
        let scale = game.cameraInput.lookScale
        return MapLook(
            mouseScale: scale,
            stickScale: GamepadGameplayInput.sensitivity(lookScale: scale)
                / GamepadGameplayInput.defaultSensitivity,
            invertsY: game.cameraInput.invertLook
        )
    }

    func setLocalMapLook(_ look: LocalMapLook?) {
        var look = look
        look?.hidesLand = !game.streamer.isInterior && worldFlags.contains(.fixedDimensions)
        game.gameSession?.localMapLook = look
    }

    /// The `NorthMarker` reference's heading, as it is. Outdoors only a world with fixed
    /// dimensions (`WRLD DATA 0x40`) reads one; elsewhere north stays up.
    var localMapNorth: Float {
        let scenes: [any CellScenePort]
        if let interior = game.streamer.interiorScene {
            scenes = [interior]
        } else {
            guard worldFlags.contains(.fixedDimensions) else { return 0 }
            scenes = game.streamer.composition.cells.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
                .compactMap { game.streamer.composition.cells[$0] }
        }
        let marker = scenes.lazy.flatMap { $0.references.sortedEntries() }
            .compactMap(\.placedReference).first { $0.base == MenuRecordData.northMarker }
        return marker?.placement.rotation.z ?? 0
    }

    func storeMarkerState(_ state: MapMarkerState, for key: ReferenceKey) {
        game.worldState.set(state, for: key)
    }

    var localMapFog: LocalMapFogState {
        game.worldState.component(LocalMapFogState.self, for: .player) ?? LocalMapFogState()
    }

    func setLocalMapFog(_ fog: LocalMapFogState) {
        game.worldState.set(fog, for: .player)
    }

    var lastExteriorPlace: LastExteriorPlace? {
        game.worldState.component(LastExteriorPlace.self, for: .player)
    }

    func setLastExteriorPlace(_ place: LastExteriorPlace?) {
        if let place {
            game.worldState.set(place, for: .player)
        } else {
            game.worldState.reset(.lastExteriorPlace, for: .player)
        }
    }

    func incrementStat(_ name: String) {
        game.worldState.incrementMiscStat(name)
    }

    func showNotification(_ text: String) {
        game.hud.showNotification(text)
    }

    func showQuestMarkers(_ targets: [QuestCompassTarget]) {
        game.hud.updateQuestTargets(targets)
    }

    func showPlayerSetMarker(_ position: SIMD3<Float>?) {
        game.hud.updatePlayerSetMarker(position)
    }

    func showCompassLocations(_ locations: [CompassLocation]) {
        game.hud.updateCompassLocations(locations)
    }

    func showWorldNotice(_ notice: WorldNotice) {
        game.messages.postWorldNotice(notice)
    }

    func ask(_ text: String, buttons: [String], answer: @escaping (Int) -> Void) {
        game.messages.presentChoices(title: nil, text: text, buttons: buttons, answer: answer)
    }

    func playDiscoveryMusic(markerType: UInt8) {
        game.audio.musicDirector?.playDiscoveryMusic(markerType: markerType)
    }

    /// A place in a child worldspace, moved onto its parent's map by the child's `ONAM`
    /// around the child's pivot.
    static func onMap(
        _ place: LastExteriorPlace, map: String, records: MenuRecordData?
    ) -> SIMD3<Float> {
        guard
            place.worldspace != map,
            let offset = records?.worldspaces[place.worldspace]?.details.mapOffset
        else { return place.position }
        let pivot = records?.mapPivot(of: place.worldspace) ?? .zero
        return offset.onParentMap(place.position, pivot: pivot)
    }
}

/// Witnesses that forward to the narrow parts of `MapWorldAdapter`.
extension MapWorldAdapter {
    public var fastTravelContext: FastTravelContext {
        var context = travelContext.fastTravelContext
        let mounts = game.mountWorld
        context.ridingDragon = !mounts.flyingMounts.isEmpty
        context.ridingHorse = mounts.riddenMount != nil && !context.ridingDragon
        context.dragonCannotFly = context.ridingDragon && !mounts.canDragonTravel
        // The flight is not a fall of the player.
        context.inAir = context.inAir && !context.ridingDragon
        return context
    }

    public func travel(to marker: MapMarkerSite, isFromMap: Bool) -> Bool {
        travel.travel(to: marker, isFromMap: isFromMap)
    }

    public var questTargets: [QuestTargetMarker] {
        quests.questTargets(from: playerPosition)
    }
}
