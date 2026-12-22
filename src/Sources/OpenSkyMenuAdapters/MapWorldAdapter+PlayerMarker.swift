// The world map's player marker: the live position outside, the last place outside when
// indoors, or the end of the route out (docs/skyrim/ui/world-map.md#the-player-marker).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
public import OpenSkyWorldInterface
import simd

extension MapWorldAdapter {
    public var exteriorWorldspace: String? {
        calls.exteriorWorldspace
    }

    public var lastExteriorPlace: LastExteriorPlace? {
        get { calls.lastExteriorPlace }
        set { calls.setLastExteriorPlace(newValue) }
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

    public func loadMapClouds() -> Bool {
        guard let session = game.gameSession, let records, let map = mapWorldspace else {
            return false
        }
        session.worldMapCloudModel = records.mapCloudModel(of: map)
        return true
    }

    /// A place in a child worldspace, moved onto its parent's map by the child's `ONAM`.
    func onMap(_ place: LastExteriorPlace, map: String) -> SIMD3<Float> {
        HostCalls.onMap(place, map: map, records: records)
    }
}
