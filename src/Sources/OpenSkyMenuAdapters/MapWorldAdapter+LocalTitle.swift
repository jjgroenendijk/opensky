// The title over the local map: docs/skyrim/ui/local-map.md#title.

import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMenus
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension MapWorldAdapter {
    public var localMapTitle: LocalMapTitle {
        let streamer = game.streamer
        let location = playerLocation
        let store = game.menuRecords?.locationStore
        let name = streamer.isInterior
            ? streamer.playerCellNames.cell
            : location.map { store?.location($0)?.location.name } ?? streamer.playerCellNames.world
        return LocalMapTitle(
            name: sites.text(name) ?? "",
            isCleared: location.map { id in
                store?.isClearable(id) == true && sites.wasCleared(location: id)
            } ?? false
        )
    }

    /// The location of the player's cell: its encounter zone's, else its own, else the world's.
    private var playerLocation: ResolvedFormID? {
        guard
            let current = game.streamer.currentCellLocation,
            let scene = game.streamer.residentScene(at: current)
        else { return nil }
        return zoneLocation(of: scene) ?? game.runtimeStateWorld.location(of: scene.locationKey)
    }

    private func zoneLocation(of scene: any CellScenePort) -> ResolvedFormID? {
        guard
            let records = game.menuRecords, let link = scene.encounterZone,
            let plugin = scene.ownerPluginName,
            let zone = records.encounterZones?.resolve(link, fromPlugin: plugin),
            let location = zone.zone.location
        else { return nil }
        return records.locationStore?.resolvedID(location, fromPlugin: zone.sourcePlugin)
    }
}
