// The world map's player marker: the live position outside, the last place outside when
// indoors, or the end of the route out (docs/engine/world-map.md#the-player-marker).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
public import OpenSkyWorldInterface
import simd

extension MapWorldAdapter {
    public var exteriorWorldspace: String? {
        game.streamer.isInterior ? nil : game.streamer.worldspaceEditorID
    }

    public var lastExteriorPlace: LastExteriorPlace? {
        get { game.worldState.component(LastExteriorPlace.self, for: .player) }
        set {
            if let newValue {
                game.worldState.set(newValue, for: .player)
            } else {
                game.worldState.reset(.lastExteriorPlace, for: .player)
            }
        }
    }

    public var mapPlayerPosition: SIMD3<Float>? {
        guard let map = mapWorldspace?.editorID else { return nil }
        if let worldspace = exteriorWorldspace, let feet = playerPosition {
            return onMap(LastExteriorPlace(worldspace: worldspace, position: feet), map: map)
        }
        if let place = lastExteriorPlace {
            return onMap(place, map: map)
        }
        guard let feet = playerPosition else { return nil }
        return quests.exitArrival(into: map, from: feet)
    }

    /// A place in a child worldspace, moved onto its parent's map by the child's `ONAM`.
    func onMap(_ place: LastExteriorPlace, map: String) -> SIMD3<Float> {
        guard
            place.worldspace != map,
            let offset = records?.worldspaces[place.worldspace]?.details.mapOffset
        else { return place.position }
        return Self.parentPosition(of: place.position, offset: offset)
    }

    /// Position ÷ scale + offset; a scale that is not above 0 counts as 1.
    static func parentPosition(
        of position: SIMD3<Float>, offset: WorldspaceMapOffset
    ) -> SIMD3<Float> {
        let scale = offset.scale.isFinite && offset.scale > 0 ? offset.scale : 1
        return position / scale + offset.offset
    }
}
