// `Game.ShakeController` entries: they stack per motor, the strongest wins, and each runs
// out by the frame time
// (docs/skyrim/scripting/papyrus-world-reads.md#usinggamepad-and-shakecontroller).

import OpenSkyAudio
import Testing

struct ControllerShakeQueueTests {
    @Test func theStrongestLiveEntryDrivesEachMotor() {
        var queue = ControllerShakeQueue()
        queue.add(small: 0.2, big: 0.9, duration: 1)
        queue.add(small: 0.6, big: 0.1, duration: 0.25)
        #expect(queue.step(seconds: 0.1, paused: false) == SoundRumble(small: 0.6, big: 0.9))
        #expect(queue.step(seconds: 0.2, paused: false) == SoundRumble(small: 0.6, big: 0.9))
        #expect(queue.step(seconds: 0.1, paused: false) == SoundRumble(small: 0.2, big: 0.9))
    }

    @Test func aDurationOfNothingShakesForOneUpdate() {
        var queue = ControllerShakeQueue()
        queue.add(small: 1, big: 1, duration: 0)
        #expect(queue.step(seconds: 1.0 / 60, paused: false) == SoundRumble(small: 1, big: 1))
        #expect(queue.isEmpty)
    }

    @Test func strengthsStayFromZeroToOne() {
        var queue = ControllerShakeQueue()
        queue.add(small: 3, big: -1, duration: 1)
        #expect(queue.step(seconds: 0.1, paused: false) == SoundRumble(small: 1, big: 0))
    }

    @Test func aPausedGameRunsTheMotorsAtNothingAndAnUpdateWithNoTimeWaits() {
        var queue = ControllerShakeQueue()
        queue.add(small: 0.5, big: 0.5, duration: 1)
        #expect(queue.step(seconds: 0.1, paused: true) == .silent)
        #expect(queue.step(seconds: 0, paused: false) == .silent)
        #expect(queue.step(seconds: 0.1, paused: false) == SoundRumble(small: 0.5, big: 0.5))
    }
}
