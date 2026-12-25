// The vampire feed and the cannibal feed of the player: how each starts, what ends it, the
// view it forces, and the crime. See condition-functions-states.md#feeding.

@testable import OpenSkyActorAdapters
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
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

    @Test func aFeedNobodySawIsNoCrime() {
        #expect(feeding.start(.vampire, by: .player, on: Self.victim))
        feeding.handle(event: PlayerFeeding.endEvent, from: .player)
        feeding.advance()
        #expect(feeding.current == nil)
        #expect(host.fakeCrime.reportVampireFeedCalls.isEmpty)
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
        feeding.advance()
        #expect(feeding.current == nil)
    }

    @Test func aClipThatCannotStartEndsTheFeed() {
        idles.plays = false
        #expect(!feeding.start(.vampire, by: .player, on: Self.victim))
        #expect(feeding.current == nil)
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
