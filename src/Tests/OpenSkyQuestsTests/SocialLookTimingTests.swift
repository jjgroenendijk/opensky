// The default look target's timing: the check and hold times of the settings, and the
// target an actor keeps when a check finds no new one.

import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyQuests
import OpenSkyQuestsInterface
import simd
import Testing

struct SocialLookTimingTests {
    private let first = ReferenceKey.plugin(name: "test.esm", objectID: 0x100)
    private let second = ReferenceKey.plugin(name: "test.esm", objectID: 0x101)
    private let settings = SocialSettings.documentedDefaults

    private func actor(_ key: ReferenceKey, x: Float) -> SocialActor {
        SocialActor(key: key, feet: SIMD3(x, 0, 0), interruptFlags: 0)
    }

    /// One look pass with the player far away.
    private func look(
        _ actors: [SocialActor], now: Double, _ settings: SocialSettings,
        _ state: inout SocialState
    ) {
        let frame = SocialFrame(
            actors: actors, now: now, isInterior: false, playerInConversation: false,
            player: SIMD3(0, 1000, 0)
        )
        _ = SocialEventCore.hellos(frame, settings: settings, state: &state) { _, _ in true }
    }

    @Test func theLookHoldAndCheckTimesComeFromTheSettings() {
        var timing = settings
        timing.lookHoldSeconds = 1
        timing.lookCheckMin = 4
        timing.lookCheckMax = 4
        timing.lookDistance = 250
        var state = SocialState()
        look([actor(first, x: 0), actor(second, x: 300)], now: 0, timing, &state)
        #expect(state.looks[first]?.target == nil, "300 units is past the look distance")
        #expect(state.looks[first]?.nextCheck == 4)
        look([actor(first, x: 0), actor(second, x: 200)], now: 2, timing, &state)
        #expect(state.looks[first]?.target == nil, "the next check is not due")
        look([actor(first, x: 0), actor(second, x: 200)], now: 4, timing, &state)
        #expect(state.looks[first]?.target == second)
        #expect(state.looks[first]?.heldUntil == 5)
    }

    @Test func anActorKeepsItsLookTargetWhenItFindsNoNewOne() {
        var state = SocialState()
        look([actor(first, x: 0), actor(second, x: 300)], now: 0, settings, &state)
        #expect(state.looks[first]?.target == second)
        look([actor(first, x: 0), actor(second, x: 900)], now: 8, settings, &state)
        #expect(state.looks[first]?.target == second)
    }

    /// One look pass with the player 200 units ahead, and the detection facts given.
    private func lookAtPlayer(
        now: Double, detects: Set<ReferenceKey>, sees: Set<ReferenceKey>,
        _ state: inout SocialState
    ) -> [SocialEventCommand] {
        var frame = SocialFrame(
            actors: [actor(first, x: 0)], now: now, isInterior: false,
            playerInConversation: false, player: SIMD3(0, 200, 0)
        )
        frame.detectsPlayer = detects
        frame.seesPlayer = sees
        return SocialEventCore.hellos(frame, settings: settings, state: &state) { _, _ in true }
    }

    /// The player is picked only by a looker that detects the player, and the pick goes to
    /// head tracking as the default target.
    @Test func onlyALookerThatDetectsThePlayerPicksThePlayer() {
        var state = SocialState()
        let unseen = lookAtPlayer(now: 0, detects: [], sees: [first], &state)
        #expect(state.looks[first]?.target == nil)
        #expect(unseen.isEmpty)
        let seen = lookAtPlayer(now: 10, detects: [first], sees: [first], &state)
        #expect(state.looks[first]?.target == .player)
        #expect(seen.contains(.defaultLook(first, at: .player)))
    }

    /// A tracked player stays while the looker keeps the line of sight, and is let go at
    /// once when it is lost, hold time or not.
    @Test func aTrackedPlayerIsDroppedWhenTheLineOfSightIsLost() {
        var state = SocialState()
        _ = lookAtPlayer(now: 0, detects: [first], sees: [first], &state)
        let kept = lookAtPlayer(now: 0.5, detects: [], sees: [first], &state)
        #expect(state.looks[first]?.target == .player)
        #expect(!kept.contains(.defaultLook(first, at: nil)))
        let lost = lookAtPlayer(now: 1, detects: [first], sees: [], &state)
        #expect(state.looks[first]?.target == nil)
        #expect(lost.contains(.defaultLook(first, at: nil)))
    }

    /// One pass of a looker beside a second NPC, with the facts `change` sets.
    private func pick(
        x: Float = 200, detects: Bool = true, canSee: Bool = true,
        _ state: inout SocialState, now: Double = 10,
        _ change: (inout SocialFrame) -> Void = { _ in }
    ) -> ReferenceKey? {
        var frame = SocialFrame(
            actors: [actor(first, x: 0), actor(second, x: x)], now: now, isInterior: false,
            playerInConversation: false, player: SIMD3(0, 1000, 0)
        )
        change(&frame)
        _ = SocialEventCore.hellos(
            frame, settings: settings, state: &state, canSee: { _, _ in canSee },
            detects: { _, _ in detects }
        )
        return state.looks[first]?.target
    }

    /// An actor that stands still needs the detection of the other NPC, not a sight line.
    @Test func aStandingLookerPicksWhomItDetects() {
        var state = SocialState()
        #expect(pick(detects: false, &state) == nil)
        state = SocialState()
        #expect(pick(canSee: false, &state) == second)
    }

    @Test func aRiderAndItsHorseDoNotLookAtEachOther() {
        var state = SocialState()
        #expect(pick(&state) { $0.actors[0].mount = second } == nil)
        #expect(state.looks[second]?.target == nil)
    }

    /// On a vehicle only the distance counts, and never the vehicle itself.
    @Test func aVehicleSkipsEveryTestButTheDistance() {
        let cart = ReferenceKey.plugin(name: "test.esm", objectID: 0x200)
        var state = SocialState()
        #expect(pick(x: 30, detects: false, &state) { $0.actors[1].vehicle = cart } == second)
        state = SocialState()
        #expect(pick(x: 900, &state) { $0.actors[1].vehicle = cart } == nil)
        state = SocialState()
        #expect(pick(&state) { $0.actors[0].vehicle = second } == nil)
    }

    @Test func aHeadThatHoldsAnotherSlotPicksNothing() {
        var state = SocialState()
        #expect(pick(&state) {
            $0.lookSlots = [first: SocialLookSlots(target: .player, picks: false)]
        } == nil)
        #expect(pick(&state, now: 20) {
            $0.lookSlots = [first: SocialLookSlots(picks: true)]
        } == second)
    }

    /// The end of a talk with the player sets the timer to one second.
    @Test func afterATalkWithThePlayerTheNextCheckIsOneSecondAway() {
        var state = SocialState()
        _ = pick(&state) {
            $0.lookSlots = [first: SocialLookSlots(picks: true, endedTalk: true)]
        }
        #expect(state.looks[first]?.target == nil)
        #expect(state.looks[first]?.nextCheck == 11)
        #expect(pick(&state, now: 11) {
            $0.lookSlots = [first: SocialLookSlots(picks: true)]
        } == second)
    }
}
