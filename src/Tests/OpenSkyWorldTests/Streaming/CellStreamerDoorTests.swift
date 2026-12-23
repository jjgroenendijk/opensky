// Proximity door activation + interior streaming suspension/resume.

@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyTerrain
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
@testable import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

private typealias Fixture = CellStreamerFixture

extension CellStreamerTests {
    @Test
    func playerDoorTransitionPublishesMotionAndCloseBoundaries() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        var phases: [InteractionAnimationPhase] = []
        streamer.events.onInteractionAnimation = { phases.append($0.phase) }
        streamer.update(cameraPosition: Fixture.center)
        let door = Fixture.door(reference: 0x10, destination: 0x20, position: Fixture.center)
        runner.complete(Fixture.coordinate(0, 0), with: .success(Self.interactiveScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            door: door,
            sounds: ModelBase.Sounds(
                activation: FormID(0xA01),
                close: FormID(0xA02),
                loop: FormID(0xA03)
            )
        )))
        streamer.update(cameraPosition: Fixture.center)

        let usePosition = Fixture.center - SIMD3<Float>(10, 0, 0)
        Self.activate(streamer, from: usePosition, toward: Fixture.center)
        #expect(phases == [.motionStarted])

        runner.completeDoorTransition(from: FormID(0x10), with: .success(DoorTransition(
            sourceDoor: FormID(0x10),
            destinationDoor: FormID(0x20),
            destinationPlacement: PlacedReference.Placement(
                position: Fixture.center, rotation: .zero
            ),
            scene: Fixture.cellScene(location: .interior(FormID(0x138CA)))
        )))
        // The finished build waits for the fade to black, 0.41 s, and no longer: no
        // `fTeleportDoorActivateDelayTimer` wait.
        streamer.update(cameraPosition: Fixture.center, frameTime: 0.3)
        #expect(phases == [.motionStarted])
        streamer.update(cameraPosition: Fixture.center, frameTime: 0.15)

        #expect(phases == [.motionStarted, .closed])
    }

    /// A door with an `Open` sequence fades from its end, and the finished build waits.
    @Test
    func aDoorWithASequenceFadesWhenItIsOpen() {
        let (runner, streamer) = Self.streamerAtDoor()
        var fades: [DoorFade] = []
        streamer.events.onDoorTransitionStarted = { fades.append($0) }
        streamer.events.onLoadDoorUsed = { _ in true }
        Self.useDoor(streamer, runner)
        streamer.update(cameraPosition: Fixture.center, frameTime: 1)
        #expect(fades.isEmpty)
        #expect(!streamer.coverage.isInterior)
        streamer.loadDoorOpened(FormID(0x99))
        #expect(fades.isEmpty, "another door opened")
        streamer.loadDoorOpened(FormID(0x10))
        streamer.loadDoorOpened(FormID(0x10))
        #expect(fades == [.normalDoor])
        streamer.update(cameraPosition: Fixture.center, frameTime: 0.3)
        #expect(!streamer.coverage.isInterior, "the view is not black yet")
        streamer.update(cameraPosition: Fixture.center, frameTime: 0.15)
        #expect(streamer.coverage.isInterior)
    }

    @Test
    func aDoorWithoutASequenceFadesAtOnce() {
        let (runner, streamer) = Self.streamerAtDoor()
        var fades: [DoorFade] = []
        streamer.events.onDoorTransitionStarted = { fades.append($0) }
        streamer.events.onLoadDoorUsed = { _ in false }
        Self.useDoor(streamer, runner)
        #expect(fades == [.normalDoor])
    }

    /// The wait has no time-out, and the player can use another door meanwhile.
    @Test
    func aDoorThatNeverOpensMovesNobody() {
        let (runner, streamer) = Self.streamerAtDoor()
        var started = 0
        var phases: [InteractionAnimationPhase] = []
        streamer.events.onDoorTransitionStarted = { _ in started += 1 }
        streamer.events.onInteractionAnimation = { phases.append($0.phase) }
        streamer.events.onLoadDoorUsed = { _ in true }
        Self.useDoor(streamer, runner)
        streamer.update(cameraPosition: Fixture.center, frameTime: 100)
        #expect(started == 0)
        #expect(!streamer.coverage.isInterior)
        #expect(!streamer.requestDoorTransition(from: FormID(0x10)), "the same door is in use")
        #expect(streamer.requestDoorTransition(from: FormID(0x30)))
        #expect(phases == [.motionStarted, .cancelled])
        streamer.loadDoorOpened(FormID(0x10))
        #expect(started == 1, "only the second door fades")
    }

    @Test
    func aDoorThatLeavesWhileItOpensMovesNobody() {
        let (runner, streamer) = Self.streamerAtDoor()
        streamer.events.onLoadDoorUsed = { _ in true }
        Self.useDoor(streamer, runner)
        streamer.update(cameraPosition: Fixture.center, frameTime: 0.1)
        streamer.loadDoorLeft(FormID(0x99))
        #expect(streamer.transitionInFlight == FormID(0x10), "another door left")
        streamer.loadDoorLeft(FormID(0x10))
        #expect(streamer.transitionInFlight == nil)
        streamer.update(cameraPosition: Fixture.center, frameTime: 1)
        #expect(!streamer.coverage.isInterior)
    }

    @Test
    func usingADoorThatStillMovesDoesNothing() {
        let (runner, streamer) = Self.streamerAtDoor()
        streamer.events.isLoadDoorMoving = { $0 == FormID(0x10) }
        Self.useDoor(streamer, runner)
        #expect(streamer.transitionInFlight == nil)
    }

    /// The use event closes the door, so its state is read before that event.
    @Test
    func usingAnOpenLoadDoorOnlyClosesIt() {
        let (runner, streamer) = Self.streamerAtDoor()
        var isOpen = true
        var fades = 0
        streamer.events.isLoadDoorOpen = { $0 == FormID(0x10) && isOpen }
        streamer.events.onInteraction.register(.scripts) { _ in isOpen = false }
        streamer.events.onDoorTransitionStarted = { _ in fades += 1 }
        Self.activate(
            streamer, from: Fixture.center - SIMD3<Float>(10, 0, 0), toward: Fixture.center
        )
        #expect(!isOpen)
        #expect(fades == 0)
        #expect(streamer.transitionInFlight == nil)
        Self.useDoor(streamer, runner)
        #expect(fades == 1)
        #expect(streamer.transitionInFlight == FormID(0x10))
    }

    private static func streamerAtDoor() -> (ManualCellBuildRunner, CellStreamer) {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        let door = Fixture.door(reference: 0x10, destination: 0x20, position: Fixture.center)
        runner.complete(Fixture.coordinate(0, 0), with: .success(interactiveScene(
            location: .exterior(Fixture.coordinate(0, 0)), door: door
        )))
        streamer.update(cameraPosition: Fixture.center)
        return (runner, streamer)
    }

    /// Uses the door and finishes the build behind it.
    private static func useDoor(_ streamer: CellStreamer, _ runner: ManualCellBuildRunner) {
        activate(streamer, from: Fixture.center - SIMD3<Float>(10, 0, 0), toward: Fixture.center)
        runner.completeDoorTransition(from: FormID(0x10), with: .success(DoorTransition(
            sourceDoor: FormID(0x10),
            destinationDoor: FormID(0x20),
            destinationPlacement: PlacedReference.Placement(
                position: Fixture.center, rotation: .zero
            ),
            scene: Fixture.cellScene(location: .interior(FormID(0x138CA)))
        )))
    }

    /// The loading menu over a door pauses the world, so its frame time is zero. The hold
    /// before the load counts in unpaused wall time, or the load never finishes.
    @Test
    func doorHoldCountsWallTimeWhileTheWorldIsPaused() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        var finished: [CellScene?] = []
        streamer.events.onDoorTransitionFinished = { finished.append($0) }
        streamer.update(cameraPosition: Fixture.center)
        let door = Fixture.door(reference: 0x10, destination: 0x20, position: Fixture.center)
        runner.complete(Fixture.coordinate(0, 0), with: .success(Self.interactiveScene(
            location: .exterior(Fixture.coordinate(0, 0)), door: door
        )))
        streamer.update(cameraPosition: Fixture.center)
        Self.activate(
            streamer, from: Fixture.center - SIMD3<Float>(10, 0, 0), toward: Fixture.center
        )
        runner.completeDoorTransition(from: FormID(0x10), with: .success(DoorTransition(
            sourceDoor: FormID(0x10),
            destinationDoor: FormID(0x20),
            destinationPlacement: PlacedReference.Placement(
                position: Fixture.center, rotation: .zero
            ),
            scene: Fixture.cellScene(location: .interior(FormID(0x138CA)))
        )))
        for _ in 0 ..< 100 {
            streamer.update(cameraPosition: Fixture.center, frameTime: 0, transitionTime: 0)
        }
        #expect(finished.isEmpty)
        streamer.update(cameraPosition: Fixture.center, frameTime: 0, transitionTime: 0.3)
        #expect(finished.isEmpty)
        streamer.update(cameraPosition: Fixture.center, frameTime: 0, transitionTime: 0.4)
        #expect(finished.count == 1)
        #expect(streamer.coverage.isInterior)
    }

    @Test
    func failedPlayerDoorTransitionCancelsMotion() {
        enum DoorFailure: Error { case broken }

        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.doorState.doors.normalFade = .none
        var phases: [InteractionAnimationPhase] = []
        streamer.events.onInteractionAnimation = { phases.append($0.phase) }
        streamer.update(cameraPosition: Fixture.center)
        let door = Fixture.door(reference: 0x10, destination: 0x20, position: Fixture.center)
        runner.complete(Fixture.coordinate(0, 0), with: .success(Self.interactiveScene(
            location: .exterior(Fixture.coordinate(0, 0)), door: door
        )))
        streamer.update(cameraPosition: Fixture.center)

        let usePosition = Fixture.center - SIMD3<Float>(10, 0, 0)
        Self.activate(streamer, from: usePosition, toward: Fixture.center)
        runner.completeDoorTransition(from: FormID(0x10), with: .failure(DoorFailure.broken))
        streamer.update(cameraPosition: Fixture.center)

        #expect(phases == [.motionStarted, .cancelled])
    }

    @Test
    func failedDoorTransitionIsCountedForAcceptance() {
        enum DoorFailure: Error { case broken }

        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.doorState.doors.normalFade = .none
        streamer.update(cameraPosition: Fixture.center)
        let outside = Fixture.door(reference: 0x10, destination: 0x20, position: Fixture.center)
        runner.complete(Fixture.coordinate(0, 0), with: .success(Self.interactiveScene(
            location: .exterior(Fixture.coordinate(0, 0)), door: outside
        )))
        streamer.update(cameraPosition: Fixture.center)
        let usePosition = Fixture.center - SIMD3<Float>(10, 0, 0)
        Self.activate(streamer, from: usePosition, toward: Fixture.center)
        runner.completeDoorTransition(from: FormID(0x10), with: .failure(DoorFailure.broken))
        streamer.update(cameraPosition: Fixture.center)

        #expect(streamer.doorState.doorTransitionFailureCount == 1)
        #expect(!streamer.coverage.isInterior)
        #expect(streamer.lastDoorArrival == nil)
    }

    @Test
    func selectedDoorEntersInteriorSuspendsGridThenReturns() {
        let runner = ManualCellBuildRunner()
        var cameras: [SceneCamera?] = []
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0) { _, camera in
            cameras.append(camera)
        }
        streamer.doorState.doors.normalFade = .none
        streamer.update(cameraPosition: Fixture.center)
        let outside = Fixture.door(reference: 0x10, destination: 0x20, position: Fixture.center)
        runner.complete(Fixture.coordinate(0, 0), with: .success(Self.interactiveScene(
            location: .exterior(Fixture.coordinate(0, 0)), door: outside
        )))
        streamer.update(cameraPosition: Fixture.center)

        let farPosition = Fixture.center + SIMD3<Float>(500, 0, 0)
        Self.activate(streamer, from: farPosition, toward: Fixture.center)
        #expect(runner.enqueuedDoorTransitions.isEmpty)
        let outsideUsePosition = Fixture.center - SIMD3<Float>(10, 0, 0)
        Self.activate(streamer, from: outsideUsePosition, toward: Fixture.center)
        #expect(runner.enqueuedDoorTransitions == [FormID(0x10)])

        let insidePosition = SIMD3<Float>(100, 200, 300)
        let inside = Fixture.door(reference: 0x20, destination: 0x10, position: insidePosition)
        let interior = Self.interactiveScene(
            location: .interior(FormID(0x138CA)), door: inside
        )
        runner.completeDoorTransition(from: FormID(0x10), with: .success(DoorTransition(
            sourceDoor: FormID(0x10),
            destinationDoor: FormID(0x20),
            destinationPlacement: PlacedReference.Placement(
                position: insidePosition, rotation: SIMD3(0.1, 0, 0.5)
            ),
            scene: interior
        )))
        streamer.update(cameraPosition: Fixture.center)
        #expect(streamer.coverage.isInterior)
        #expect(cameras.last.flatMap(\.self)?.eye == insidePosition)

        let exteriorBuildCount = runner.enqueued.count
        streamer.update(cameraPosition: CellGridManager.cellCenter(of: Fixture.coordinate(20, 20)))
        #expect(runner.enqueued.count == exteriorBuildCount)

        let insideUsePosition = insidePosition - SIMD3<Float>(10, 0, 0)
        Self.activate(streamer, from: insideUsePosition, toward: insidePosition)
        #expect(runner.enqueuedDoorTransitions == [FormID(0x10), FormID(0x20)])
        let outsideScene = Self.interactiveScene(
            location: .exterior(Fixture.coordinate(0, 0)), door: outside
        )
        runner.completeDoorTransition(from: FormID(0x20), with: .success(DoorTransition(
            sourceDoor: FormID(0x20),
            destinationDoor: FormID(0x10),
            destinationPlacement: PlacedReference.Placement(
                position: Fixture.center, rotation: .zero
            ),
            scene: outsideScene
        )))
        streamer.update(cameraPosition: insidePosition)
        #expect(!streamer.coverage.isInterior)
        #expect(cameras.last.flatMap(\.self)?.eye == Fixture.center)
    }

    private static func interactiveScene(
        location: CellSceneLocation,
        door: PlacedDoor,
        sounds: ModelBase.Sounds? = nil
    ) -> CellScene {
        let reference = door.reference
        return Fixture.cellScene(
            location: location,
            doors: [door],
            interactions: [
                reference: Fixture.interaction(
                    reference: reference.rawValue,
                    position: door.position,
                    sounds: sounds
                )
            ],
            staticCollision: Fixture.collision(
                reference: reference.rawValue,
                position: door.position
            )
        )
    }

    private static func activate(
        _ streamer: CellStreamer,
        from origin: SIMD3<Float>,
        toward target: SIMD3<Float>
    ) {
        streamer.update(
            cameraPosition: origin,
            interactionRay: Fixture.interactionRay(from: origin, to: target),
            activate: true
        )
    }
}
