// The vampire feed and the cannibal feed of the player: how each starts, what ends it, the
// view it forces, and the crime. See condition-functions-states.md#feeding.

@testable import OpenSkyActorAdapters
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PlayerFeedingTests {
    private final class Idles {
        var plays = true
        var actors: [ReferenceKey] = []
        var targets: [ReferenceKey] = []
    }

    private static let victim = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let vampire = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    private let host = ActorHost()
    private let idles = Idles()
    private let session = FakeGameSessionPort()
    private let motion = FakeSessionMotionPort()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let feeding: PlayerFeeding

    init() {
        session.motion = motion
        session.movementModeValue = .thirdPerson
        host.gameSession = session
        bridge.scriptedStateResult = ScriptedReferenceState()
        host.fakeScripts.bridge = bridge
        feeding = PlayerFeeding(game: host) { [idles] _, actor, target in
            idles.actors.append(actor)
            idles.targets.append(target)
            return idles.plays
        }
        setVictim(isDead: false)
    }

    private func setVictim(isDead: Bool) {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.victim, feet: .zero, isDead: isDead
        )
    }

    private func detect() {
        let runtime = FakePerceptionRuntimePort()
        runtime.observersDetectingResult = [Self.vampire]
        host.fakePerception.runtime = runtime
    }

    /// The feed runs until the clip's event, and it ends at the step after that.
    @Test func theVampireFeedEndsAfterItsEvent() {
        detect()
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        #expect(feeding.current == .vampire)
        #expect(!feeding.start(.vampire, by: .player, on: Self.victim), "one feed at a time")
        feeding.advance()
        feeding.handle(event: "VampireFeedEnd", from: Self.victim)
        feeding.advance()
        #expect(feeding.current == .vampire, "the event of another actor ends nothing")
        feeding.handle(event: "vampirefeedend", from: .player)
        #expect(feeding.current == .vampire)
        feeding.advance()
        #expect(feeding.current == nil)
        #expect(host.fakeCrime.reportVampireFeedCalls == [Self.victim])
        #expect(idles.actors == [.player])
        #expect(session.setMovementModeCalls.isEmpty)
    }

    /// The events of the player's own graph reach the feed.
    @Test func theGraphOfThePlayerEndsItsFeed() {
        let vehicles = VehicleWorldAdapter(game: host, riders: host, feeding: feeding)
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        vehicles.handlePlayerGraphEvent("VampireFeedEnd")
        feeding.advance()
        #expect(feeding.current == nil)
        host.fakeIdleWorld.idles = host.fakeIdles
        host.fakeIdles.endKillMoveHoldResult = .notHeld
        PlayerAnimationEventStep(game: host).hear(["pairedStop", "VampireFeedEnd"], killer: nil)
        #expect(
            host.fakeVehicleWorld.handlePlayerGraphEventCalls == ["pairedStop", "VampireFeedEnd"]
        )
    }

    @Test func aFeedNobodySawIsNoCrime() {
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        feeding.handle(event: "VampireFeedEnd", from: .player)
        feeding.advance()
        #expect(feeding.current == nil)
        #expect(host.fakeCrime.reportVampireFeedCalls.isEmpty)
    }

    @Test(arguments: [true, false])
    func aTeammateOrASummonIsNoWitness(isTeammate: Bool) {
        detect()
        if isTeammate {
            bridge.scriptedStateResult = ScriptedReferenceState(
                flags: [ScriptedStateName.playerTeammate: true]
            )
        } else {
            let loop = FakeCombatLoopRuntimePort()
            loop.commanders = [Self.vampire: .player]
            host.fakeCombat.loop = loop
        }
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        feeding.handle(event: "VampireFeedEnd", from: .player)
        feeding.advance()
        #expect(host.fakeCrime.reportVampireFeedCalls.isEmpty)
    }

    /// The seat of a sleeper that got in from the left, 48 units west of the bed.
    private func layVictim(animation: UInt16 = FurnitureSeat.sleepAnimation, entry: UInt16 = 8) {
        host.fakeFurniture.occupancies[Self.victim] = FurnitureOccupancy(
            seat: PackageSeat(
                furniture: .generated(9), index: 0,
                seat: FurnitureSeat(
                    position: .zero, heading: 0, animationType: animation, keyword: nil
                )
            ),
            entry: entry
        )
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
    }

    private var bedside: SIMD3<Float> {
        SIMD3(-FurnitureSeat.standDistance, 0, 0)
    }

    /// The player stands where the sleeper got in, and the clip ends as any idle does.
    @Test func aFeedInABedEndsWhenItsIdleIsFinished() throws {
        detect()
        layVictim()
        let idlePort = FakeIdlePort.standing()
        host.fakeIdleWorld.idles = idlePort
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        #expect(session.placePlayerFeetCalls == [bedside])
        let use = try #require(idlePort.recordFurnitureCalls.first?.use)
        #expect(use.entry == 0x80000)
        session.walkController.feetPosition = bedside
        feeding.handle(event: "IdleFurnitureExit", from: .player)
        feeding.advance()
        #expect(feeding.current == .vampire, "the exit event finishes no idle")
        feeding.handle(event: "PickNewIdle", from: .player)
        feeding.advance()
        #expect(feeding.current == nil)
        #expect(host.fakeCrime.reportVampireFeedCalls == [Self.victim])
        #expect(idlePort.recordFurnitureCalls.last?.use == nil)
    }

    @Test func aPlayerFarFromTheBedComesBackAndAsksAgain() {
        layVictim()
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        session.walkController.feetPosition = bedside + SIMD3(0, 41, 0)
        feeding.handle(event: "PickNewIdle", from: .player)
        feeding.advance()
        #expect(feeding.current == .vampire)
        #expect(session.placePlayerFeetCalls == [bedside, bedside])
        #expect(idles.targets.count == 2)
    }

    @Test func aBedWithNoEntryPointStartsNoFeed() {
        detect()
        layVictim(entry: 0)
        #expect(!feeding.start(.vampire, by: .player, on: Self.victim))
        #expect(feeding.current == nil)
        #expect(idles.actors.isEmpty)
        #expect(host.fakeCrime.reportVampireFeedCalls.isEmpty)
    }

    /// Somebody on a chair gets the failsafe idle. It ends as the clip at a bed does, or at the
    /// next step when it cannot start.
    @Test(arguments: [true, false])
    func theFailsafeIdleEndsTheFeed(plays: Bool) {
        detect()
        layVictim(animation: FurnitureSeat.sitAnimation)
        idles.plays = plays
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        #expect(session.placePlayerFeetCalls.isEmpty)
        feeding.handle(event: "PickNewIdle", from: .player)
        #expect(host.fakeCrime.reportVampireFeedCalls.isEmpty)
        feeding.advance()
        #expect(feeding.current == nil)
        #expect(host.fakeCrime.reportVampireFeedCalls == [Self.victim])
    }

    @Test func aFirstPersonViewIsForcedOutAndComesBack() {
        session.movementModeValue = .walk
        motion.thirdPersonTargetZoom = 0.4
        motion.thirdPersonSavedZoom = 0.6
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        #expect(session.setMovementModeCalls == [.thirdPerson])
        session.movementModeValue = .thirdPerson
        feeding.stop()
        feeding.stop()
        #expect(session.setMovementModeCalls == [.thirdPerson, .walk])
        #expect(motion.setThirdPersonZoomCalls.map(\.target)
            == [PointOfViewToggle.closestZoom, 0.4])
        #expect(motion.setThirdPersonZoomCalls.map(\.saved) == [0.6, 0.6])
    }

    @Test func aDrawnWeaponGoesAwayFirst() {
        let melee = FakeMeleeCombatRuntimePort()
        melee.state.drawStateValue = .drawn
        host.fakeCombat.melee = melee
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        #expect(melee.setWeaponDrawnCalls == [false])
        melee.state.drawStateValue = .sheathing
        feeding.advance()
        #expect(idles.actors.isEmpty)
        melee.state.drawStateValue = .sheathed
        feeding.advance()
        #expect(idles.targets == [Self.victim])
        #expect(melee.setWeaponDrawnCalls.count == 1)
    }

    enum Interruption: CaseIterable, Sendable {
        case death, unload, disable, fight
    }

    @Test(arguments: Interruption.allCases)
    func aVampireFeedEndsWithItsTargetOrAFight(cause: Interruption) {
        let loop = FakeCombatLoopRuntimePort()
        host.fakeCombat.loop = loop
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        switch cause {
        case .death: setVictim(isDead: true)
        case .unload: host.fakeActorWorld.combatActorResult = nil
        case .disable: host.fakeWorldState.componentResult = ReferenceEnableState.disabled
        case .fight: loop.isPlayerInCombat = true
        }
        detect()
        feeding.advance()
        #expect(feeding.current == nil)
        #expect(host.fakeCrime.reportVampireFeedCalls.isEmpty)
    }

    @Test func aClipThatCannotStartEndsTheFeed() {
        detect()
        idles.plays = false
        #expect(!feeding.start(.vampire, by: .player, on: Self.victim))
        #expect(feeding.current == nil)
        #expect(host.fakeCrime.reportVampireFeedCalls == [Self.victim])
        #expect(!feeding.start(.vampire, by: Self.vampire, on: Self.victim))
    }

    /// The body is marked as eaten when the clip starts, and the next step ends the feed.
    @Test func theCannibalFeedLastsOneStep() {
        #expect(!feeding.start(.cannibal, by: .player, on: Self.victim), "it is alive")
        setVictim(isDead: true)
        #expect(feeding.start(.cannibal, by: .player, on: Self.victim))
        #expect(feeding.current == .cannibal)
        #expect(bridge.updateScriptedStateCalls == [Self.victim])
        feeding.advance()
        #expect(feeding.current == nil)
        #expect(host.fakeCrime.reportVampireFeedCalls.isEmpty)
        bridge.scriptedStateResult = ScriptedReferenceState(flags: [ScriptedStateName.eaten: true])
        #expect(!feeding.start(.cannibal, by: .player, on: Self.victim), "it was eaten before")
    }

    @Test func anNPCFeedsWithoutThePlayer() {
        #expect(feeding.start(.vampire, by: Self.vampire, on: Self.victim))
        #expect(feeding.current == nil)
        #expect(idles.actors == [Self.vampire])
        feeding.advance()
    }
}
