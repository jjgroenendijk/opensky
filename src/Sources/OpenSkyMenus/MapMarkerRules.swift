// Map marker discovery and the marker list the map shows. Pure: positions and
// states in, changes out. Distances are the game settings measured from
// Skyrim.esm (docs/skyrim/ui/world-map.md).

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyWorldInterface
import simd

nonisolated public enum MapMarkerChange: Equatable, Sendable {
    /// The player came close for the first time; the HUD names the place.
    case discovered(ReferenceKey, name: String)
}

nonisolated public enum MapMarkerRules {
    /// How far the player can move before the compass gets its next list.
    static let compassMargin: Float = 128

    /// The enabled markers near enough for the compass, which drops the too distant ones of
    /// them in each frame (docs/skyrim/ui/compass-markers.md#location-markers).
    public static func compassLocations(
        _ sites: [MapMarkerSite], player: SIMD3<Float>, settings: MenuMapSettings,
        isEnabled: (ReferenceKey) -> Bool
    ) -> [CompassLocation] {
        let reach = settings.compassDistance + compassMargin
        return sites.compactMap { site in
            guard
                simd_distance(site.position, player) <= reach, isEnabled(site.key)
            else { return nil }
            return CompassLocation(
                position: site.position, isTravelTarget: site.state.canTravelTo,
                iconType: site.iconType
            )
        }
    }

    /// Discovers each marker closer to `player` than its own radius, or the reveal distance
    /// without one. A discovered marker is also visible and a travel target.
    public static func discover(
        _ sites: inout [MapMarkerSite], player: SIMD3<Float>, settings: MenuMapSettings
    ) -> [MapMarkerChange] {
        var changes: [MapMarkerChange] = []
        for index in sites.indices {
            let site = sites[index]
            let reach = site.revealRadius > 0 ? site.revealRadius : settings.revealDistance
            guard
                !(site.state.isVisible && site.state.canTravelTo),
                simd_distance(site.position, player) < reach
            else { continue }
            sites[index].state = MapMarkerState(
                isVisible: true,
                isDiscovered: true,
                canTravelTo: true
            )
            changes.append(.discovered(sites[index].key, name: sites[index].name))
        }
        return changes
    }

    /// `AddToMap(abAllowFastTravel)`: shows the marker; travel only when asked.
    /// Adding never takes travel away.
    public static func addToMap(_ state: MapMarkerState, allowFastTravel: Bool) -> MapMarkerState {
        MapMarkerState(
            isVisible: true, isDiscovered: state.isDiscovered,
            canTravelTo: state.canTravelTo || allowFastTravel
        )
    }

    /// The markers the world map draws: visible ones, nearest first.
    static func shown(
        _ sites: [MapMarkerSite],
        around point: SIMD3<Float>
    ) -> [MapMarkerSite] {
        sites.filter(\.state.isVisible).sorted {
            simd_distance_squared($0.position, point) < simd_distance_squared($1.position, point)
        }
    }
}
