// The world map's LOD build: the whole map world at the locked levels, off the main thread
// beside the cell builds (docs/skyrim/ui/world-map.md#world-map).

import Dispatch
import OpenSkyRenderResources
public import OpenSkyTerrain
import Synchronization

nonisolated extension CellSceneProvider {
    public func buildMapLOD(worldspaceEditorID _: String) throws -> DistantLODScene? {
        nil
    }
}

nonisolated extension BuilderCellSceneProvider {
    public func buildMapLOD(worldspaceEditorID: String) throws -> DistantLODScene? {
        try builder.textures.batchLoads {
            try builder.terrainBuilder.distantLOD.buildMapLOD(
                worldspaceEditorID: worldspaceEditorID
            )
        }
    }
}

nonisolated extension CellBuildRunning {
    public func enqueueMapLOD(worldspaceEditorID _: String) {}

    public func drainCompletedMapLOD() -> [MapLODBuildResult] {
        []
    }
}

nonisolated extension SerialCellBuildRunner {
    public func enqueueMapLOD(worldspaceEditorID: String) {
        queue.async { [self] in
            let result = provider.withLock { provider in
                Result { try provider.buildMapLOD(worldspaceEditorID: worldspaceEditorID) }
            }
            results.withLock {
                $0.mapLOD.append(MapLODBuildResult(
                    worldspaceEditorID: worldspaceEditorID, result: result
                ))
            }
        }
    }

    public func drainCompletedMapLOD() -> [MapLODBuildResult] {
        results.withLock { state in
            defer { state.mapLOD.removeAll(keepingCapacity: true) }
            return state.mapLOD
        }
    }
}
