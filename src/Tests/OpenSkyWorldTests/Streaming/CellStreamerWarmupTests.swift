// The streamer asks the runner to warm up the next requested cells before each build,
// each cell once (docs/skyrim/world/cell-streaming.md#warm-up).

import Foundation
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldTesting
import Testing

private typealias Fixture = CellStreamerFixture

@MainActor
struct CellStreamerWarmupTests {
    private static func void(_ coordinate: CellCoordinate) -> Result<CellScene, any Error> {
        .failure(CellSceneError.cellNotFound(
            worldspaceEditorID: "Tamriel", gridX: coordinate.x, gridY: coordinate.y
        ))
    }

    @Test func eachBuildWarmsTheNextTwoRequestsBeforeItIsQueued() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner)
        streamer.update(cameraPosition: Fixture.center)
        #expect(runner.enqueuedWarmUps == [Array(streamer.requests.prefix(2))])
    }

    @Test func aCellIsWarmedOnlyOnce() throws {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner)
        streamer.update(cameraPosition: Fixture.center)
        let first = try #require(runner.enqueued.first)
        runner.complete(first, with: Self.void(first))
        streamer.update(cameraPosition: Fixture.center)
        #expect(runner.enqueued.count == 2)
        let warmed = runner.enqueuedWarmUps.flatMap(\.self)
        #expect(Set(warmed).count == warmed.count)
        #expect(runner.enqueuedWarmUps.last?.count == 1)
        #expect(!warmed.contains(first))
    }
}
