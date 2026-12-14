// The player's cell names come from the cell the grid centres on.

@testable import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldTesting
import Testing

extension CellStreamerTests {
    @Test
    func thePlayersCellNamesComeFromTheCentreCell() {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner)
        streamer.update(cameraPosition: CellStreamerFixture.center)
        #expect(streamer.playerCellNames.cell == nil)
        var scene = CellStreamerFixture.cellScene()
        scene.cellName = .inline("Riverwood")
        scene.worldspaceName = .inline("Skyrim")
        runner.complete(CellStreamerFixture.coordinate(0, 0), with: .success(scene))
        streamer.update(cameraPosition: CellStreamerFixture.center)
        #expect(streamer.playerCellNames.cell == .inline("Riverwood"))
        #expect(streamer.playerCellNames.world == .inline("Skyrim"))
    }
}
