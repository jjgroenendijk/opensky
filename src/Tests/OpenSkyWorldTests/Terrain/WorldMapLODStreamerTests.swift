// The world map's LOD in the streamer: asked for by world, drawn once its build arrives,
// and dropped when the map closes (docs/skyrim/ui/world-map.md#world-map).

@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyRendering
@testable import OpenSkyTerrain
@testable import OpenSkyWorld
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

nonisolated private final class MapLODRunner: CellBuildRunning {
    private(set) var mapRequests: [String] = []
    private var readyMap: [MapLODBuildResult] = []

    func enqueue(_: CellCoordinate, state _: WorldStateSnapshot) {}

    func drainCompleted() -> [CellBuildResult] {
        []
    }

    func enqueueEviction(droppingMeshKeys _: Set<String>, droppingTextureKeys _: Set<String>) {}

    func enqueueMapLOD(worldspaceEditorID: String) {
        mapRequests.append(worldspaceEditorID)
    }

    func completeMap(_ worldspace: String, blocks: Int) {
        readyMap.append(MapLODBuildResult(
            worldspaceEditorID: worldspace,
            result: .success(DistantLODScene(
                renderScene: RenderScene(instances: []),
                assets: CellAssets(meshKeys: ["map"], textureKeys: []),
                blockCount: blocks,
                missingBlockCount: 0
            ))
        ))
    }

    func drainCompletedMapLOD() -> [MapLODBuildResult] {
        let out = readyMap
        readyMap.removeAll()
        return out
    }
}

@MainActor
struct WorldMapLODStreamerTests {
    private static let center = CellCoordinate(x: 0, y: 0)

    @Test func theMapLODDrawsOnceItsBuildArrivesAndGoesWhenTheMapCloses() {
        let runner = MapLODRunner()
        let streamer = CellStreamer(center: Self.center, radius: 1, runner: runner) { _, _ in }
        let position = CellGridManager.cellCenter(of: Self.center)
        streamer.showWorldMapLOD("Tamriel")
        streamer.showWorldMapLOD("tamriel")
        #expect(runner.mapRequests == ["Tamriel"])
        #expect(streamer.worldMapLODWorld == "Tamriel")
        #expect(streamer.worldMapLODBlockCount == nil)
        #expect(streamer.worldMapLandHeight(at: .zero) == nil)

        runner.completeMap("Tamriel", blocks: 7)
        streamer.update(cameraPosition: position)
        #expect(streamer.worldMapLODBlockCount == 7)
        #expect(streamer.mapLOD.builtCount == 1)
        #expect(streamer.worldMapLandHeight(at: .zero) == nil, "no block has land")
        #expect(streamer.skyStaticReferences.isEmpty)

        streamer.showWorldMapLOD(nil)
        #expect(streamer.worldMapLODWorld == nil)
        #expect(streamer.worldMapLODBlockCount == nil)
    }

    @Test func aRunnerWithoutMapLODBuildsNone() {
        let runner = ManualCellBuildRunner()
        runner.enqueueMapLOD(worldspaceEditorID: "Tamriel")
        #expect(runner.drainCompletedMapLOD().isEmpty)
    }

    @Test func aBuildForAMapThatClosedIsDropped() {
        let runner = MapLODRunner()
        let streamer = CellStreamer(center: Self.center, radius: 1, runner: runner) { _, _ in }
        streamer.showWorldMapLOD("Tamriel")
        streamer.showWorldMapLOD("DLC2SolstheimWorld")
        runner.completeMap("Tamriel", blocks: 3)
        streamer.update(cameraPosition: CellGridManager.cellCenter(of: Self.center))
        #expect(streamer.worldMapLODWorld == "DLC2SolstheimWorld")
        #expect(streamer.worldMapLODBlockCount == nil)
        #expect(runner.mapRequests == ["Tamriel", "DLC2SolstheimWorld"])
    }
}
