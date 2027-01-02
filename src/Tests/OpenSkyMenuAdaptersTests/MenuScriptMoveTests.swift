// `MoveTo` on the player: the call stores the place, and the next frame makes the move
// (docs/skyrim/scripting/papyrus-moveto.md#the-player).

import Foundation
import OpenSkyAgentControl
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMenuAdapters
import OpenSkyMenusInterface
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

    private func place(
        at location: CellSceneLocation?, worldspace: String?, heading: Float = 0,
        isEnabled: Bool = true
    ) {
        guard let entry = attempt({ try FakeRuntimeStateWorld.referenceEntry(objectID: 0x500) })
        else { return }
        var state = ReferenceState(baseline: entry)
        state.transform = ReferenceTransformOverride(
            position: Self.feet, rotation: SIMD3(0.5, 0.5, heading), scale: 1
        )
        state.enableState = isEnabled ? .enabled : .disabled
        bridge.placementResult = ReferencePlacement(
            state: state, location: location, worldspace: worldspace
        )
    }

    private var moves: [(place: SavePlayerPlace, isShort: Bool)] {
        host.fakeAgentWorld.moveJobCalls
    }

    /// The script waits on the gift menu's token.
    @Test func aScriptOpensTheGiftMenu() throws {
        let actor = ReferenceKey.generated(31)
        let item = ReferenceKey.generated(30)
        let gift = try #require(host.fakeMenuScreens.gift as? FakeGiftMenuPort)
        gift.openForScriptResult = 7
        #expect(menus.showGiftMenu(
            actor: actor, giving: true, filter: [item, nil], showsStolenItems: true
        ) == 7)
        let call = try #require(gift.openForScriptCalls.first)
        #expect(call.actor == actor)
        #expect(call.request == GiftMenuRequest(
            giving: true, filter: [item], showsStolenItems: true
        ))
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
        #expect(host.fakeMountWorld.fallOffCallCount == (isShort ? 0 : 1))
    }

    @Test func aMoveIntoAnInteriorIsLong() {
        place(at: .interior(FormID(0x42)), worldspace: nil)
        menus.movePlayer(to: Self.target, offset: .zero, matchesRotation: true)
        host.fakeSimulationClock.frame = 1
        steps(Self.feet)
        #expect(moves.map(\.isShort) == [false])
    }

    /// A slow device runs few frames in 30 seconds, so the opening scripts get 900 as well.
    @Test(arguments: [(31.0, 900, 0), (29.0, 2000, 0), (31.0, 901, 1)])
    func theNewGameCoverWaitsForTheTimeAndTheFrames(seconds: Double, frames: Int, lifts: Int) {
        menus.teleports.coverUntilFirstMove()
        host.fakeSimulationClock.nowValue = seconds
        host.fakeSimulationClock.frame = frames
        steps(.zero)
        #expect(host.fakeLoadingScreens.liftRunningWorldCoverCallCount == lifts)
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

    /// The player is put into furniture as soon as the move ends, with no walk-in.
    @Test(arguments: [true, false])
    func aMoveToFurnitureSeatsThePlayerUnlessItIsDisabled(isEnabled: Bool) {
        place(
            at: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "Tamriel", isEnabled: isEnabled
        )
        host.fakeFurniture.useResult = .failure(.noFreeSeat)
        arrive()
        #expect(host.fakeFurniture.useCalls.map(\.furniture)
            == (isEnabled ? [Self.target] : []))
        #expect(host.fakeFurniture.useCalls.allSatisfy { $0.instantly })
    }

    @Test func aMoveThatFailsSeatsNobody() {
        place(at: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "Tamriel")
        arrive(.failure(AgentFailure(.invalidArgument, "no cell")))
        #expect(host.fakeFurniture.useCalls.isEmpty)
    }

    /// An item in a container has no place of its own, so the player goes to the container.
    @Test func anItemInAContainerSendsThePlayerToTheContainer() {
        let chest = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x501)
        let inventory = FakeInventoryRuntimePort()
        inventory.holderResult = InventoryHolder(key: chest, owner: .generated, cell: nil)
        let items = FakeWorldItemRuntimePort()
        items.inventory = inventory
        host.fakeInventory.runtime = items
        place(at: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "Tamriel")
        menus.movePlayer(to: Self.target, offset: .zero, matchesRotation: true)
        #expect(inventory.holderCalls == [Self.target])
        #expect(bridge.placementCalls == [chest])
    }

    private func arrive(_ result: Result<AgentJSON, AgentFailure> = .success(.null)) {
        let job = FakeAgentTeleportJobPort()
        job.waitValue = AgentWait { _ in .done(result) }
        host.fakeAgentWorld.moveJobError = nil
        host.fakeAgentWorld.moveJobResult = job
        menus.movePlayer(to: Self.target, offset: .zero, matchesRotation: true)
        host.fakeSimulationClock.frame = 1
        steps(Self.feet)
        steps(Self.feet)
    }
}
