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

    /// The location of the player's cell.
    private var playerLocation: ResolvedFormID? {
        let streamer = game.streamer
        return streamer.currentCellLocation
            .flatMap { streamer.residentScene(at: $0) }
            .flatMap { game.runtimeStateWorld.location(of: $0.locationKey) }
    }
}
