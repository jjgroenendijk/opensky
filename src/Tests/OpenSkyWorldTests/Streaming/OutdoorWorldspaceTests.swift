// The worldspace the player was last outdoors in, which an interior build gets for its sky
// (docs/skyrim/sky/modes.md).

import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct OutdoorWorldspaceTests {
    @Test func aLoadIndoorsForgetsTheWorldUntilTheArrival() {
        var outdoors = OutdoorWorldspace()
        #expect(outdoors.last == nil)
        outdoors.note("Tamriel")
        outdoors.forget(untilInterior: true)
        outdoors.note("Tamriel")
        #expect(outdoors.last == nil, "the player still stands in the game before")
        outdoors.enteredInterior()
        #expect(outdoors.last == nil)
        outdoors.note("Sovngarde")
        #expect(outdoors.last == "Sovngarde")
        outdoors.forget(untilInterior: false)
        outdoors.note("Tamriel")
        #expect(outdoors.last == "Tamriel")
    }

    @Test func aDoorBuildGetsTheWorldThePlayerStoodIn() {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner)
        streamer.update(cameraPosition: CellStreamerFixture.center)
        #expect(streamer.transitions.transitionState().lastOutdoorWorldspace == nil)
        runner.complete(
            CellStreamerFixture.coordinate(0, 0), with: .success(CellStreamerFixture.cellScene())
        )
        streamer.update(cameraPosition: CellStreamerFixture.center)
        streamer.update(cameraPosition: CellStreamerFixture.center)
        #expect(streamer.requestDoorTransition(from: FormID(0x10)))
        #expect(
            runner.enqueuedDoorTransitionStates.last?.lastOutdoorWorldspace
                == streamer.worldspaceEditorID
        )
        streamer.gameLoaded(indoors: true)
        #expect(streamer.transitions.transitionState().lastOutdoorWorldspace == nil)
    }
}
