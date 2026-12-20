// Runtime state of map markers. The marker record's
// flags give the start state; a script or the player changes it, and saves keep
// it. See docs/skyrim/ui/world-map.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// One marker's state where it differs from its record.
nonisolated public struct MapMarkerState: WorldStateComponent, Sendable {
    /// Shown on the world map.
    public var isVisible: Bool
    /// The player came close; the map then shows its full icon.
    public var isDiscovered: Bool
    public var canTravelTo: Bool

    public static var componentKind: WorldStateComponentKind {
        .mapMarker
    }

    public init(isVisible: Bool, isDiscovered: Bool, canTravelTo: Bool) {
        self.isVisible = isVisible
        self.isDiscovered = isDiscovered
        self.canTravelTo = canTravelTo
    }

    /// The start state from the REFR `FNAM` flags. A marker with the travel flag
    /// set in the plugin is a place the player starts out knowing.
    public init(record: MapMarker) {
        self.init(
            isVisible: record.isVisible, isDiscovered: record.isVisible && record.canTravelTo,
            canTravelTo: record.canTravelTo
        )
    }
}

nonisolated extension WorldStateComponentKind {
    /// A map marker's visible, discovered, and travel flags. Keyed by the marker.
    public static let mapMarker = Self(rawValue: "mapMarker", order: 27, affectsCellBuild: false)
    /// The local map's seen squares (`LocalMapFogState`). Keyed by the player.
    public static let localMapFog = Self(
        rawValue: "localMapFog",
        order: 28,
        affectsCellBuild: false
    )
}
