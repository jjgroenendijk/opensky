// Which visibility data a distant ring is asked for: the player's cell and its neighbours,
// or none while the camera is high above the cell
// (docs/skyrim/world/distant-lod.md#visibility-data).

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyRendering
@testable import OpenSkyTerrain
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

private typealias Fixture = CellStreamerFixture

@MainActor
struct CellStreamerLODVisibilityTests {
    private static func bits(of cell: CellCoordinate) -> Data {
        Data([UInt8(truncatingIfNeeded: cell.x + 2), UInt8(truncatingIfNeeded: cell.y + 2), 0, 0])
    }

    /// A flat cell at height 0 whose `TVDT` names its own coordinate.
    private static func cellScene(at cell: CellCoordinate) throws -> CellScene {
        var scene = Fixture.cellScene()
        scene.maxHeights = try CellMaxHeights(data: Data(count: 4 + 32 * 32))
        scene.lodVisibility = bits(of: cell)
        return scene
    }

    private static func settledStreamer(
        cameraHeight: Float
    ) throws -> (CellStreamer, ManualCellBuildRunner) {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 2)
        let origin = Fixture.coordinate(0, 0)
        var camera = CellGridManager.cellCenter(of: origin)
        camera.z = cameraHeight
        streamer.update(cameraPosition: camera)
        var built: Set<CellCoordinate> = []
        for _ in 0 ..< 40 {
            for cell in runner.enqueued
                where streamer.core.inFlight.contains(cell) && !built.contains(cell)
            {
                built.insert(cell)
                try runner.complete(cell, with: .success(cellScene(at: cell)))
            }
            streamer.update(cameraPosition: camera)
        }
        return (streamer, runner)
    }

    @Test func aRingTakesThePlayersCellAndItsNeighbours() throws {
        let (streamer, runner) = try Self.settledStreamer(cameraHeight: 100)
        let origin = Fixture.coordinate(0, 0)
        #expect(streamer.coverageReadout.lodVisibilityCell == origin)
        #expect(streamer.coverageReadout.lodVisibilityOff == nil)
        let last = try #require(runner.requestedLODVisibility.last)
        let asked = try #require(last)
        #expect(asked.cell == origin)
        #expect(asked.own == Self.bits(of: origin))
        #expect(asked.neighbours == LODCellVisibility.neighbourCells(of: origin).map(Self.bits))
    }

    @Test func aCameraHighAboveTheCellAsksForEveryBlock() throws {
        let (streamer, runner) = try Self.settledStreamer(cameraHeight: 2049)
        #expect(streamer.coverageReadout.lodVisibilityCell == nil)
        #expect(streamer.coverageReadout.lodVisibilityOff == .cameraAboveCell)
        #expect(!runner.requestedLODVisibility.isEmpty)
        #expect(runner.requestedLODVisibility.allSatisfy { $0 == nil })
    }

    /// Without a free camera the same height turns the test off; the world map does so always.
    @Test func aFreeCameraKeepsTheTestOnAtAnyHeight() throws {
        let (streamer, _) = try Self.settledStreamer(cameraHeight: 2049)
        streamer.isFreeFly = true
        #expect(streamer.coverageReadout.lodVisibilityOff == nil)
        streamer.showWorldMapLOD("Tamriel")
        #expect(streamer.coverageReadout.lodVisibilityOff == .cameraAboveCell)
    }

    @Test func aCameraThatRisesAboveTheCellAsksForANewRing() throws {
        let (streamer, runner) = try Self.settledStreamer(cameraHeight: 0)
        let origin = Fixture.coordinate(0, 0)
        runner.completeDistantLOD(origin, with: DistantLODScene(
            renderScene: RenderScene(instances: []), assets: CellAssets(),
            blockCount: 1, missingBlockCount: 0
        ))
        var camera = CellGridManager.cellCenter(of: origin)
        streamer.update(cameraPosition: camera)
        let asked = runner.requestedLODVisibility.count
        camera.z = 5000
        streamer.update(cameraPosition: camera)
        #expect(runner.requestedLODVisibility.count == asked + 1)
        #expect(runner.requestedLODVisibility.last == .some(nil))
    }
}
