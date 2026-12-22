// A door transition that fails or whose build never arrives must not block the next one.

@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRenderCore
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldTesting
import simd
import Testing

private typealias Fixture = CellStreamerFixture

@MainActor
struct CellStreamerDoorTimeoutTests {
    private let door = FormID(0x10)

    private func transition(worldspace: String? = nil) -> DoorTransition {
        DoorTransition(
            sourceDoor: door,
            destinationDoor: FormID(0x20),
            destinationPlacement: PlacedReference.Placement(
                position: Fixture.center, rotation: .zero
            ),
            scene: Fixture.cellScene(
                location: worldspace == nil
                    ? .interior(FormID(0x138CA)) : .exterior(Fixture.coordinate(0, 0))
            ),
            worldspaceEditorID: worldspace
        )
    }

    /// Lets `seconds` of real time pass while the cover pauses the world.
    private func wait(_ seconds: Int, _ streamer: CellStreamer) {
        for _ in 0 ..< seconds {
            streamer.update(cameraPosition: Fixture.center, frameTime: 0, transitionTime: 1)
        }
    }

    @Test
    func aFailedBuildReportsItsEndAndFreesTheNextTransition() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        var ends: [CellScene?] = []
        streamer.events.onDoorTransitionFinished = { ends.append($0) }
        streamer.update(cameraPosition: Fixture.center)
        #expect(streamer.transitions.requestDoorTransition(from: door))
        runner.completeDoorTransition(
            from: door, with: .failure(CellSceneError.doorReferenceNotFound(formID: door))
        )
        wait(1, streamer)
        #expect(ends.count == 1)
        #expect(ends.allSatisfy { $0 == nil })
        #expect(streamer.transitions.requestDoorTransition(from: FormID(0x30)))
    }

    @Test
    func aBuildThatNeverArrivesFailsAfterTheLimit() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        var ends: [CellScene?] = []
        streamer.events.onDoorTransitionFinished = { ends.append($0) }
        streamer.update(cameraPosition: Fixture.center)
        #expect(streamer.transitions.requestDoorTransition(from: door))
        wait(60, streamer)
        #expect(ends.isEmpty)
        #expect(!streamer.transitions.requestDoorTransition(from: FormID(0x30)))
        wait(1, streamer)
        #expect(ends.count == 1)
        #expect(ends.allSatisfy { $0 == nil })
        #expect(streamer.doorState.doorTransitionFailureCount == 1)
        #expect(streamer.transitions.requestDoorTransition(from: FormID(0x30)))
    }

    @Test
    func aLateResultIsDroppedAndTheRunnerGoesBack() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        #expect(streamer.transitions.requestDoorTransition(from: door))
        wait(61, streamer)
        let shown = streamer.worldspaceEditorID
        runner.completeDoorTransition(
            from: door, with: .success(transition(worldspace: "RiftenWorld"))
        )
        wait(1, streamer)
        #expect(streamer.worldspaceEditorID == shown)
        #expect(runner.enqueuedWorldspaces == [shown])
        #expect(streamer.lastDoorArrival == nil)
    }

    /// The runner builds one door once at a time, so the late result answers the new use.
    @Test
    func usingTheSameDoorAgainTakesTheLateResult() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        #expect(streamer.transitions.requestDoorTransition(from: door))
        wait(61, streamer)
        #expect(streamer.transitions.requestDoorTransition(from: door))
        runner.completeDoorTransition(from: door, with: .success(transition()))
        wait(1, streamer)
        #expect(streamer.coverage.isInterior)
    }

    /// Stands the player in the interior behind `door` while that interior is built again.
    private func rebuildingInterior(_ runner: ManualCellBuildRunner) -> CellStreamer {
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        _ = streamer.transitions.requestDoorTransition(from: door)
        runner.completeDoorTransition(from: door, with: .success(transition()))
        wait(1, streamer)
        streamer.interiorMutationSequence = .max
        wait(1, streamer)
        return streamer
    }

    @Test
    func aDoorPressReplacesARunningRebuildOfTheInterior() {
        let runner = ManualCellBuildRunner()
        let streamer = rebuildingInterior(runner)
        #expect(streamer.interiorRebuildInFlight)
        let exit = FormID(0x30)
        #expect(streamer.transitions.requestDoorTransition(from: exit))
        #expect(!streamer.interiorRebuildInFlight)
        #expect(runner.enqueuedDoorTransitions == [door, door, exit])
        // The rebuild still arrives first. It must not count as the door's result.
        runner.completeDoorTransition(from: door, with: .success(transition()))
        wait(1, streamer)
        #expect(streamer.transitionInFlight == exit)
    }

    @Test(arguments: [false, true])
    func travelOutDropsARunningRebuildOfTheInterior(toOtherWorld: Bool) {
        let runner = ManualCellBuildRunner()
        let streamer = rebuildingInterior(runner)
        let camera = SceneCamera.teleport(
            placement: PlacedReference.Placement(position: Fixture.center, rotation: .zero)
        )
        if toOtherWorld {
            streamer.enterWorldspace("RiftenWorld", camera: camera)
        } else {
            streamer.leaveInterior(camera: camera)
        }
        #expect(streamer.transitionInFlight == nil)
        runner.completeDoorTransition(from: door, with: .success(transition()))
        wait(1, streamer)
        #expect(!streamer.coverage.isInterior)
    }
}
