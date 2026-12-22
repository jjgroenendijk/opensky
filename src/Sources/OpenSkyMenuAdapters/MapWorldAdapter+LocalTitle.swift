// The title over the local map: docs/skyrim/quests/cleared-locations.md#turning-cleared.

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
            : location.flatMap { store?.location($0)?.location.name }
        return LocalMapTitle(
            name: sites.text(name) ?? "",
            isCleared: location.map { id in
                store?.isClearable(id) == true && sites.wasCleared(location: id)
            } ?? false
        )
    }

    /// The `XLCN` location of the cell the player stands in.
    private var playerLocation: ResolvedFormID? {
        guard
            let current = game.streamer.currentCellLocation,
            let scene = game.streamer.residentScene(at: current)
        else { return nil }
        return game.runtimeStateWorld.location(of: scene.locationKey)
    }
}
