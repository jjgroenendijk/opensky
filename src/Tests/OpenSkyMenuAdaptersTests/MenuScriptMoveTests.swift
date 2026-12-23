// `MoveTo` on the player: the call stores the place, and the next frame makes the move
// (docs/skyrim/scripting/papyrus-moveto.md#the-player).

import Foundation
import OpenSkyAgentControl
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyRenderCore
import OpenSkySaveInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct MenuScriptMoveTests {
    private static let target = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x500)
    private static let feet = SIMD3<Float>(100, 200, 300)
    private let host = MenuHost()
    private let menus: MenuWorldAdapter
    private let steps = FrameSchedule<FrameStep, SIMD3<Float>>()
    private let bridge = FakePapyrusWorldStateBridgePort()

    init() {
        menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        host.fakeSimulationClock.nowValue = 0
        host.fakeScripts.bridge = bridge
        // The fake records the move, then refuses it, so no job needs a world.
        host.fakeAgentWorld.moveJobError = AgentFailure(.invalidArgument, "no cell")
        host.fakeStreamer.worldspaceEditorID = "Tamriel"
        let session = FakeGameSessionPort()
        session.frameStepsValue = steps
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0.25, pitch: 0)
        host.gameSession = session
    }

    private func place(at location: CellSceneLocation?, worldspace: String?, heading: Float = 0) {
        guard let entry = attempt({ try FakeRuntimeStateWorld.referenceEntry(objectID: 0x500) })
        else { return }
        var state = ReferenceState(baseline: entry)
        state.transform = ReferenceTransformOverride(
            position: Self.feet, rotation: SIMD3(0.5, 0.5, heading), scale: 1
        )
        bridge.placementResult = ReferencePlacement(
            state: state, location: location, worldspace: worldspace
        )
    }

    private var moves: [(place: SavePlayerPlace, isShort: Bool)] {
        host.fakeAgentWorld.moveJobCalls
    }

    @Test func theMoveRunsInTheNextFrameWithTheOffsetAndTheHeading() throws {
        place(at: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "Tamriel", heading: 1)
        menus.movePlayer(to: Self.target, offset: SIMD3(1, 2, 3), matchesRotation: true)
        steps(.zero)
        #expect(moves.isEmpty)

        host.fakeSimulationClock.frame = 1
        steps(.zero)
        steps(.zero)
        #expect(moves.count == 1)
        let move = try #require(moves.first)
        #expect(move.isShort)
        #expect(move.place.feet == Self.feet + SIMD3(1, 2, 3))
        #expect(abs(move.place.yaw - (.pi / 2 - 1)) < 0.001)
        #expect(move.place.worldspace == "Tamriel")
    }

    @Test func withoutTheRotationThePlayerKeepsTheHeading() {
        place(at: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "Tamriel", heading: 1)
        menus.movePlayer(to: Self.target, offset: .zero, matchesRotation: false)
        host.fakeSimulationClock.frame = 1
        steps(.zero)
        #expect(moves.map(\.place.yaw) == [0.25])
    }

    /// Farther than 4,096 units horizontally, another worldspace, or an interior shows a
    /// loading screen.
    @Test(arguments: [
        (SIMD3<Float>(100, 4296, 0), "Tamriel", true),
        (SIMD3<Float>(100, 4297, 0), "Tamriel", false),
        (SIMD3<Float>(100, 200, 9000), "Tamriel", true),
        (SIMD3<Float>(100, 200, 300), "RiftenWorld", false)
    ])
    func onlyANearPlaceOfTheSameWorldspaceIsShort(
        from feet: SIMD3<Float>, worldspace: String, isShort: Bool
    ) {
        place(at: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: worldspace)
        menus.movePlayer(to: Self.target, offset: .zero, matchesRotation: true)
        host.fakeSimulationClock.frame = 1
        steps(feet)
        #expect(moves.map(\.isShort) == [isShort])
    }

    @Test func aMoveIntoAnInteriorIsLong() {
        place(at: .interior(FormID(0x42)), worldspace: nil)
        menus.movePlayer(to: Self.target, offset: .zero, matchesRotation: true)
        host.fakeSimulationClock.frame = 1
        steps(Self.feet)
        #expect(moves.map(\.isShort) == [false])
    }

    /// The world is not loaded before the first move of a new game.
    @Test func theFirstMoveOfANewGameIsLong() {
        menus.teleports.coverUntilFirstMove()
        place(at: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "Tamriel")
        menus.movePlayer(to: Self.target, offset: .zero, matchesRotation: true)
        host.fakeSimulationClock.frame = 1
        steps(Self.feet)
        #expect(moves.map(\.isShort) == [false])
    }

    @Test func aTargetInNoCellIsRefused() {
        place(at: nil, worldspace: nil)
        menus.movePlayer(to: Self.target, offset: .zero, matchesRotation: true)
        host.fakeSimulationClock.frame = 1
        steps(.zero)
        #expect(moves.isEmpty)
        #expect(host.fakeHud.showNotificationCalls.count == 1)
    }
}
