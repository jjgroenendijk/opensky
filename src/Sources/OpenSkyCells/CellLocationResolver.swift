// The location a built cell belongs to: its encounter zone's, else its `XLCN` link, else the
// location whose cell list holds the exterior cell, else its worldspace's location. See
// docs/skyrim/ui/local-map.md#title and docs/skyrim/formats/locations.md#cell-link.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldState

nonisolated public struct CellLocationResolver: Sendable {
    public let store: LocationStore
    private let encounterZones: EncounterZoneStore?
    private let cells: LocationCellMap

    public init(store: LocationStore, encounterZones: EncounterZoneStore? = nil) {
        self.store = store
        self.encounterZones = encounterZones
        cells = LocationCellMap(store: store)
    }

    func location(of scene: CellScene) -> ResolvedFormID? {
        location(of: scene.locationKey)
    }

    public func location(of scene: CellLocationKey) -> ResolvedFormID? {
        if let zoned = zoneLocation(of: scene) {
            return zoned
        }
        if
            let link = scene.locationLink,
            let plugin = scene.ownerPluginName,
            let linked = store.resolvedID(link, fromPlugin: plugin)
        {
            return linked
        }
        guard
            case let .exterior(coordinate)? = scene.location,
            let worldspace = scene.worldspace.flatMap({
                store.resolvedID($0, fromPlugin: FormIDResolver.loadOrderSpaceName)
            })
        else { return nil }
        return cells.location(worldspace: worldspace, x: coordinate.x, y: coordinate.y)
            ?? store.worldspaceLocations[worldspace]
    }

    /// The location at a point outdoors where no cell is loaded: the location that lists the
    /// square, else the encounter zone's of the worldspace, else the worldspace's own
    /// (docs/skyrim/scripting/condition-functions-unloaded.md#where-the-actor-is).
    public func unloadedLocation(of scene: CellLocationKey) -> ResolvedFormID? {
        guard
            case let .exterior(square)? = scene.location,
            let worldspace = scene.worldspace.flatMap({
                store.resolvedID($0, fromPlugin: FormIDResolver.loadOrderSpaceName)
            })
        else { return location(of: scene) }
        return cells.location(worldspace: worldspace, x: square.x, y: square.y)
            ?? zoneLocation(of: scene) ?? store.worldspaceLocations[worldspace]
    }

    private func zoneLocation(of scene: CellLocationKey) -> ResolvedFormID? {
        guard
            let link = scene.encounterZone, let plugin = scene.ownerPluginName,
            let zone = encounterZones?.resolve(link, fromPlugin: plugin),
            let location = zone.zone.location
        else { return nil }
        return store.resolvedID(location, fromPlugin: zone.sourcePlugin)
    }

    /// The `NAM1` music type of the cell's location, in the load-order FormID space.
    public func musicType(of scene: CellLocationKey) -> FormID? {
        location(of: scene).flatMap(store.musicType(of:))
    }
}
