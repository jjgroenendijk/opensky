// A new game at a chosen place: the story skip, the hour, the move, and what
// happens on arrival, over the generated fakes.

import Foundation
import OpenSkyAgentControl
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyMenuAdapters
import OpenSkyMenusInterface
import OpenSkySaveInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct MenuNewGameTests {
    private let host = MenuHost()
    private let menus: MenuWorldAdapter

    init() {
        menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        host.fakeAgentWorld.performResult = .done(.success(.null))
        // A refused move ends at once, so the arrival steps run in the same call.
        host.fakeAgentWorld.teleportJobToAgentTeleportTargetError = AgentFailure(
            .invalidArgument, "no cell"
        )
    }

    @Test func aPlaceStartSkipsTheOpeningSetsTheHourAndFinishesOnArrival() throws {
        let plan = LaunchNewGame(
            start: .exterior(worldspace: "Tamriel", x: 6, y: -2), hour: 24,
            weather: "SkyrimClear", story: .helgenRalof, opensRaceMenu: true, items: .thief
        )
        try menus.newGame.startNewGame(plan)
        #expect(host.fakeStoryWorld.skipOpeningQuestCalls == [.ralof])
        #expect(host.fakeStoryWorld.startOpeningQuestCallCount == 0)
        #expect(host.fakeAgentWorld.teleportJobToAgentTeleportTargetCalls
            == [.grid(x: 6, y: -2, worldspace: "Tamriel")])
        let commands = host.fakeAgentWorld.performCalls
        #expect(commands.first == .setTime(hour: 0))
        #expect(commands.dropFirst().first == .weather("SkyrimClear"))
        #expect(commands.count == 2 + LaunchItemPreset.thief.items.count)
        #expect(host.fakeRaceMenu.openCalls == [false])
        #expect(menus.lastNewGame == AgentNewGameRequest(
            start: "exterior:Tamriel:6:-2", hour: 24, weather: "SkyrimClear",
            story: "helgen-ralof", items: "thief", opensRaceMenu: true
        ))
    }

    @Test func aNewGameBringsADeadPlayerBackAndClosesTheDeathBox() throws {
        try menus.startNewGame(AgentNewGameRequest(start: "cell:QASmoke", opensRaceMenu: false))
        #expect(host.fakeMessages.closeAllCallCount == 1)
        #expect(host.fakeRagdoll.resetForLoadCallCount == 1)
    }

    /// A new game started during the opening ride leaves the carts and the cart HUD behind.
    @Test func aNewGameEndsEveryRideAndTheCartHUD() throws {
        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock()
        let locomotion = FakeLocomotionBridgePort()
        session.locomotion = locomotion
        host.gameSession = session
        try menus.startNewGame(AgentNewGameRequest(start: "cell:QASmoke", opensRaceMenu: false))
        #expect(host.fakeVehicleWorld.leaveAllVehiclesCallCount == 1)
        // The ride's script left the body in the cart idle; a new player starts standing.
        #expect(locomotion.restartGraphsCallCount == 1)
        #expect(session.motion.setThirdPersonZoomCalls.map(\.target) == [0])
        #expect(session.motion.setThirdPersonOffsetCalls == [.zero])
    }

    /// The old game's conversation, idles, and package steps do not reach the new one.
    @Test func aNewGameDropsWhatTheActorsDid() throws {
        try menus.startNewGame(AgentNewGameRequest(start: "cell:QASmoke", opensRaceMenu: false))
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        #expect(idles.restoreIdlePlaysCalls == [[:]])
        #expect(host.fakeDialogueMenu.dropHeldConversationCallCount == 1)
        #expect(host.fakePackages.sessionReplacedCallCount == 1)
        #expect(host.fakeStreamer.actors.dropNPCMovementCallCount == 1)
    }

    /// The weekday goes on from the days of the game before.
    @Test func aNewGameKeepsTheCountOfDays() throws {
        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock(year: 201, month: 8, day: 20, hour: 13)
        host.gameSession = session
        try menus.startNewGame(AgentNewGameRequest(start: "cell:QASmoke", opensRaceMenu: false))
        #expect(session.gameClock.carriedDays == 3)
        #expect(session.gameClock.totalGameSeconds == GameClock().totalGameSeconds)
    }

    @Test func aPlainPlaceStartChangesOnlyThePlace() throws {
        #expect(menus.lastNewGame == nil)
        try menus.startNewGame(AgentNewGameRequest(start: "cell:QASmoke", opensRaceMenu: false))
        #expect(host.fakeStoryWorld.skipOpeningQuestCalls.isEmpty)
        #expect(host.fakeAgentWorld.teleportJobToAgentTeleportTargetCalls == [.cell("QASmoke")])
        #expect(host.fakeAgentWorld.performCalls.isEmpty)
        #expect(host.fakeRaceMenu.openCalls.isEmpty)
        #expect(menus.lastNewGame?.start == "cell:QASmoke")
    }

    @Test func theTitleMenusCellStartOpensTheRaceMenu() {
        menus.startNewGame(at: .cell("QASmoke"))
        #expect(host.fakeAgentWorld.teleportJobToAgentTeleportTargetCalls == [.cell("QASmoke")])
        #expect(host.fakeRaceMenu.openCalls == [false])
        #expect(host.fakeStoryWorld.startOpeningQuestCallCount == 0)
    }

    @Test func aRefusedArrivalStepShowsAsANotification() throws {
        host.fakeAgentWorld.performError = AgentFailure(.notFound, "no item 'IronSword'")
        try menus.newGame.startNewGame(LaunchNewGame(
            start: .cell("QASmoke"), story: .helgenHadvar, opensRaceMenu: false, items: .warrior
        ))
        #expect(host.fakeStoryWorld.skipOpeningQuestCalls == [.hadvar])
        #expect(host.fakeHud.showNotificationCalls.contains("New game: no item 'IronSword'"))
    }

    @Test func badTextAndAMissingMarkerAreRefusedBeforeAnythingChanges() {
        #expect(throws: AgentFailure.self) {
            try menus.startNewGame(AgentNewGameRequest(start: "cell:QASmoke", story: "done"))
        }
        #expect(throws: AgentFailure.self) {
            try menus.newGame.startNewGame(LaunchNewGame(
                start: .marker(worldspace: "Tamriel", plugin: "Skyrim.esm", objectID: 0x900)
            ))
        }
        #expect(host.fakeAgentWorld.teleportJobToAgentTeleportTargetCalls.isEmpty)
        #expect(host.fakeAgentWorld.teleportJobToSavePlayerPlaceCalls.isEmpty)
        #expect(menus.lastNewGame == nil)
    }

    @Test func theArrivalStepsAreTheWeatherThenTheItems() {
        let plan = LaunchNewGame(start: .cell("QASmoke"), weather: "SkyrimClear", items: .mage)
        let steps = MenuWorldNewGameAdapter.arrivalSteps(of: plan)
        #expect(steps.first == .weather("SkyrimClear"))
        #expect(steps.count == 1 + LaunchItemPreset.mage.items.count)
        #expect(MenuWorldNewGameAdapter.arrivalSteps(of: LaunchNewGame(start: .cell("X"))).isEmpty)
    }

    /// The map keeps the last place outside of the loaded game, so it is told of an indoor one.
    @Test func aLoadedPlaceTellsTheMapWhetherThePlayerIsIndoors() {
        host.fakeAgentWorld.teleportJobToSavePlayerPlaceError = AgentFailure(
            .invalidArgument, "no cell"
        )
        let cells: [CellSceneLocation] = [
            .interior(FormID(0x900)), .exterior(CellCoordinate(x: 1, y: 2))
        ]
        let session = FakeGameSessionPort()
        let motion = FakeSessionMotionPort()
        session.motion = motion
        host.gameSession = session
        let zoom = SaveCameraZoom(target: 0.5, saved: 0.25, offset: SIMD3(0, -100, 20))
        for (cell, zoom) in zip(cells, [zoom, nil]) {
            menus.restorePlayerPlace(SavePlayerPlace(cell: cell, feet: .zero, yaw: 0, zoom: zoom))
        }
        #expect(motion.setThirdPersonZoomCalls.map(\.target) == [0.5])
        #expect(motion.setThirdPersonZoomCalls.map(\.saved) == [0.25])
        #expect(motion.setThirdPersonOffsetCalls == [SIMD3(0, -100, 20)])
        #expect(host.fakeMapMenu.gameLoadedCalls == [true, false])
        #expect(host.fakeStreamer.gameLoadedCalls == [true, false])
        #expect(host.fakeAgentWorld.teleportJobToSavePlayerPlaceCalls.map(\.cell) == cells)
    }

    @Test func aCoveredMoveKeepsItsCoverUntilTheAreaAroundTheArrivalIsIn() {
        let session = FakeGameSessionPort()
        let schedule = FrameSchedule<FrameStep, SIMD3<Float>>()
        session.frameStepsValue = schedule
        host.gameSession = session
        let job = FakeAgentTeleportJobPort()
        job.waitValue = AgentWait { _ in .done(.success(.null)) }
        host.fakeAgentWorld.viewJobResult = job
        menus.teleports.followView(AgentViewTarget(
            feet: .zero, yawDegrees: 0, pitchDegrees: 0, worldspace: "Tamriel",
            interiorCell: nil, hour: nil, weather: nil
        ))
        schedule(.zero)
        schedule(.zero)
        #expect(host.fakeLoadingScreens.loadFinishedCalls.isEmpty)
        host.fakeStreamer.startAreaReady = true
        schedule(.zero)
        #expect(host.fakeLoadingScreens.loadFinishedCalls == [0])
        #expect(session.setMovementModeCalls.count == 1)
    }
}
