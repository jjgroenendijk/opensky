// The title and the doors of the local map: docs/skyrim/ui/local-map.md.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMenus
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorldInterface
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

extension MapWorldAdapter {
    /// The load doors and random doors of the player's cell, or outdoors of the loaded grid,
    /// that the player has seen.
    public var localMapDoors: [LocalMapDoor] {
        if let scene = game.streamer.interiorScene {
            guard case let .interior(cell)? = scene.location else { return [] }
            return doors(of: scene, interior: cell)
        }
        let cells = game.streamer.composition.cells.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        return cells.flatMap { cell in
            game.streamer.composition.cells[cell].map { doors(of: $0, interior: nil) } ?? []
        }
    }

    /// A random door without a teleport has no name.
    private func doors(of scene: any CellScenePort, interior: FormID?) -> [LocalMapDoor] {
        let fog = localMapFog
        return scene.doors.compactMap { door in
            guard
                let entry = scene.references.entry(for: door.reference),
                entry.placedReference?.base != MenuRecordData.markerDoor
            else { return nil }
            let name = door.destination.flatMap { _ in
                game.streamer.interactionName(reference: door.reference)
            }
            return LocalMapDoor(key: entry.key, name: name ?? "", position: door.position)
        }.filter {
            $0.isShown(fog: fog, interior: interior, planes: scene.localMapHidePlanes)
        }
    }
}
