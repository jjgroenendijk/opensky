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
}
