// An automatic door is used when the player's distance comes in past 350 units, once per
// approach, and not while Activate is locked with fighting free.

@testable import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
@testable import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

private typealias Fixture = CellStreamerFixture

extension CellStreamerTests {
    @Test
    func comingWithinReachOfAnAutomaticDoorStartsItsTransitionOnce() {
        let scene = Self.automaticDoorScene()
        let (runner, walk) = (scene.runner, scene.walk)
        walk(400)
        walk(400)
        #expect(runner.enqueuedDoorTransitions.isEmpty)
        walk(340)
        #expect(runner.enqueuedDoorTransitions == [FormID(0x10)])
        walk(10)
        #expect(runner.enqueuedDoorTransitions == [FormID(0x10)])
    }

    @Test
    func arrivingWithinReachOfAnAutomaticDoorDoesNotUseIt() {
        let scene = Self.automaticDoorScene()
        let (runner, walk) = (scene.runner, scene.walk)
        walk(100)
        walk(50)
        #expect(runner.enqueuedDoorTransitions.isEmpty)
    }

    @Test
    func aLockedActivateStopsAnAutomaticDoorAndItsToLine() {
        let scene = Self.automaticDoorScene()
        let (runner, walk, streamer) = (scene.runner, scene.walk, scene.streamer)
        streamer.doorState.automaticDoorsLocked = true
        walk(800)
        walk(600)
        #expect(streamer.doorState.shownAutomaticDoor == nil)
        walk(300)
        #expect(runner.enqueuedDoorTransitions.isEmpty)
    }

    @Test
    func comingWithin700UnitsShowsTheToLineUntilThePlayerLeaves() {
        let scene = Self.automaticDoorScene()
        let (walk, streamer) = (scene.walk, scene.streamer)
        walk(800)
        walk(600)
        #expect(streamer.doorState.shownAutomaticDoor == FormID(0x10))
        #expect(streamer.transitions.shownAutomaticDoor()?.interaction.reference == FormID(0x10))
        walk(750)
        #expect(streamer.doorState.shownAutomaticDoor == nil)
    }

    @Test
    func anAutomaticDoorRefusesARiderAndSaysWhy() {
        let scene = Self.automaticDoorScene()
        let (runner, streamer) = (scene.runner, scene.streamer)
        var refusals: [ActivationRefusal] = []
        streamer.activationGate.refusals.register(.mount) { refusals.append($0.refusal) }
        for distance: Float in [800, 600, 300] {
            let feet = Fixture.center + SIMD3<Float>(distance, 0, 0)
            streamer.doorState.riderFeet = feet
            streamer.update(cameraPosition: feet)
        }
        #expect(refusals == [.mounted, .mounted])
        #expect(runner.enqueuedDoorTransitions.isEmpty)
        #expect(streamer.doorState.shownAutomaticDoor == nil)
    }

    @Test
    func aDoorIntoALoadedCellShowsThatCellsPlace() {
        #expect(Self.shownDoorName(placeName: "Whiterun Hold", worldName: "Skyrim")
            == "Whiterun Hold")
        #expect(Self.shownDoorName(placeName: nil, worldName: "Skyrim") == "Skyrim")
        #expect(Self.shownDoorName(placeName: nil, worldName: nil) == "Wilderness")
    }

    @Test
    func aDoorIntoACellThatIsNotLoadedKeepsItsBuiltName() {
        #expect(Self.shownDoorName(
            placeName: "Whiterun Hold", worldName: "Skyrim", arrivalWorld: 0x99
        ) == "Test Door")
        #expect(Self.shownDoorName(
            placeName: "Whiterun Hold", worldName: "Skyrim", arrivalCell: (5, 5)
        ) == "Test Door")
    }

    /// The To line's name for a door that leads into `arrivalCell`, while cell (0, 0) of
    /// world 0x3C is loaded.
    private static func shownDoorName(
        placeName: String?, worldName: String?, arrivalWorld: UInt32 = 0x3C,
        arrivalCell: (Int32, Int32) = (0, 0)
    ) -> String? {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        var interaction = Fixture.interaction(reference: 0x10, position: Fixture.center)
        interaction.isAutomaticDoor = true
        interaction.arrival = LoadDoorArrival(
            worldspace: FormID(arrivalWorld),
            cell: Fixture.coordinate(arrivalCell.0, arrivalCell.1), worldName: worldName
        )
        var scene = Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: [interaction.reference: interaction], worldspace: FormID(0x3C)
        )
        scene.placeName = placeName
        runner.complete(Fixture.coordinate(0, 0), with: .success(scene))
        streamer.update(cameraPosition: Fixture.center)
        streamer.doorState.shownAutomaticDoor = interaction.reference
        let shown = streamer.transitions.shownAutomaticDoor()?.interaction.name
        #expect(streamer.residents.interactionName(reference: interaction.reference) == shown)
        return shown
    }
}

/// A streamer with one automatic door at the fixture's centre.
struct AutomaticDoorScene {
    let runner: ManualCellBuildRunner
    let streamer: CellStreamer
    /// Moves the player to this distance east of the door.
    let walk: (Float) -> Void
}

extension CellStreamerTests {
    static func automaticDoorScene() -> AutomaticDoorScene {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        let door = Fixture.door(reference: 0x10, destination: 0x20, position: Fixture.center)
        var interaction = Fixture.interaction(reference: 0x10, position: Fixture.center)
        interaction.isAutomaticDoor = true
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            doors: [door],
            interactions: [door.reference: interaction]
        )))
        return AutomaticDoorScene(runner: runner, streamer: streamer) { distance in
            let feet = Fixture.center + SIMD3<Float>(distance, 0, 0)
            streamer.update(
                cameraPosition: feet, playerCapsule: PlayerCapsuleState(feetPosition: feet)
            )
        }
    }
}
