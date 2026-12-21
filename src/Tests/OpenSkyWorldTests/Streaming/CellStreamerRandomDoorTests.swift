// A used random door darkens the view only once its search found a target. A failed search
// shows its message with no cover (docs/skyrim/world/random-doors.md).

@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

private typealias Fixture = CellStreamerFixture

@MainActor
struct CellStreamerRandomDoorTests {
    private let runner = ManualCellBuildRunner()
    private let streamer: CellStreamer
    private let door = PlacedDoor(
        reference: FormID(0x10), position: Fixture.center, destination: nil
    )

    init() {
        streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
    }

    /// Lets `seconds` of real time pass while the cover pauses the world.
    private func wait(_ seconds: Float) {
        streamer.update(cameraPosition: Fixture.center, frameTime: 0, transitionTime: seconds)
    }

    @Test func aFailedSearchShowsItsMessageWithNoCover() {
        var started = 0
        var messages = 0
        var searches: [RandomDoorSearch] = []
        streamer.events.onDoorTransitionStarted = { _ in started += 1 }
        streamer.events.onRandomDoorLeadsNowhere = { messages += 1 }
        streamer.events.onRandomDoorSearched = { searches.append($0) }
        let search = RandomDoorSearch(base: .generated(1), lastIndex: 0)

        #expect(streamer.transitions.requestDoorTransition(door, fade: .normalDoor))
        runner.completeDoorTransition(from: door.reference, with: .failure(
            CellSceneError.randomDoorLeadsNowhere(formID: door.reference, search: search)
        ))
        wait(0.1)
        #expect(started == 0)
        #expect(messages == 1)
        #expect(searches == [search])
        #expect(streamer.transitionInFlight == nil)
    }

    @Test func aFoundTargetFadesBeforeTheSceneSwaps() {
        var fades: [DoorFade] = []
        streamer.events.onDoorTransitionStarted = { fades.append($0) }
        #expect(streamer.transitions.requestDoorTransition(door, fade: .normalDoor))
        streamer.doorState.doorMotionInteraction = Fixture.interaction(
            reference: door.reference.rawValue, position: door.position, sounds: nil
        )
        wait(0.1)
        #expect(fades.isEmpty)
        runner.completeDoorTransition(from: door.reference, with: .success(DoorTransition(
            sourceDoor: door.reference,
            destinationDoor: FormID(0x20),
            destinationPlacement: PlacedReference.Placement(
                position: Fixture.center, rotation: .zero
            ),
            scene: Fixture.cellScene(location: .interior(FormID(0x138CA)))
        )))
        wait(0.1)
        #expect(fades == [.normalDoor])
        #expect(!streamer.coverage.isInterior, "the view is not black yet")
        wait(0.5)
        #expect(streamer.coverage.isInterior)
        #expect(fades.count == 1)
    }
}
