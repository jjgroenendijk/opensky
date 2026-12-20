// The streamer hands out the attached references of its resident scenes
// (docs/skyrim/formats/placed-references.md).

import OpenSkyCells
import OpenSkyGameData
import OpenSkyTerrain
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct CellStreamerAttachedReferenceTests {
    @Test func residentScenesListTheirAttachedReferences() {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        let cell = CellStreamerFixture.coordinate(0, 0)
        let camera = CellGridManager.cellCenter(of: cell)
        streamer.update(cameraPosition: camera)
        #expect(streamer.props.residentAttachedReferences().isEmpty)

        var scene = CellStreamerFixture.cellScene(location: .exterior(cell))
        let attached = CellAttachedReference(
            child: 0x20, parent: 0x10, node: "REF_ATTACH_NODE",
            parentPlacement: matrix_identity_float4x4, nodeRest: matrix_identity_float4x4
        )
        scene.attachedReferences = [attached]
        runner.complete(cell, with: .success(scene))
        streamer.update(cameraPosition: camera)
        #expect(streamer.props.residentAttachedReferences() == [attached])
    }
}
