// The map's calls into the session: the HUD, messages, music, the map camera, the
// streamed cell, and the saved map state.

import OpenSkyCamera
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyMenusInterface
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

    /// Indoors the exterior grid can stay resident; only the interior's own box counts.
    var localMapBounds: (min: SIMD3<Float>, max: SIMD3<Float>)? {
        guard let interior = game.streamer.interiorScene else {
            return game.streamer.composition.composedBounds()
        }
        return interior.bounds
    }

    func setCinematicCamera(_ pose: CinematicCameraPose?) {
        game.gameSession?.setCinematicCamera(pose)
    }

    func setLocalMapLook(_ look: LocalMapLook?) {
        game.gameSession?.localMapLook = look
    }

    /// The `NorthMarker` reference's heading, as it is. Outdoors only a world with fixed
    /// dimensions (`WRLD DATA 0x40`) reads one; elsewhere north stays up.
    var localMapNorth: Float {
        let scenes: [any CellScenePort]
        if let interior = game.streamer.interiorScene {
            scenes = [interior]
        } else {
            let world = game.menuRecords?.menuRecords?.worldspaces[
                game.streamer.worldspaceEditorID
            ]
            guard world?.flags.contains(.fixedDimensions) == true else { return 0 }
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

    /// A place in a child worldspace, moved onto its parent's map by the child's `ONAM`.
    static func onMap(
        _ place: LastExteriorPlace, map: String, worldspaces: [String: Worldspace]
    ) -> SIMD3<Float> {
        guard
            place.worldspace != map,
            let offset = worldspaces[place.worldspace]?.details.mapOffset
        else { return place.position }
        return parentPosition(of: place.position, offset: offset)
    }

    /// Position ÷ scale + offset; a scale that is not above 0 counts as 1.
    static func parentPosition(
        of position: SIMD3<Float>, offset: WorldspaceMapOffset
    ) -> SIMD3<Float> {
        let scale = offset.scale.isFinite && offset.scale > 0 ? offset.scale : 1
        return position / scale + offset.offset
    }
}
