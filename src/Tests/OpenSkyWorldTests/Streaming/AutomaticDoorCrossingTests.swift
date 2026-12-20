// The automatic door's distance thresholds and its exemption from the Activate lock.

import OpenSkyWorldInterface
import Testing

struct AutomaticDoorCrossingTests {
    private let settings = DoorSettings.vanilla

    @Test func onlyACrossingInwardFires() {
        let entering = AutomaticDoorCrossing.between(400, 350, settings: settings)
        #expect(entering == AutomaticDoorCrossing(entersActivate: true))
        let inside = AutomaticDoorCrossing.between(300, 200, settings: settings)
        #expect(inside == AutomaticDoorCrossing())
        let both = AutomaticDoorCrossing.between(900, 100, settings: settings)
        #expect(both == AutomaticDoorCrossing(entersDisplay: true, entersActivate: true))
    }

    @Test func goingOutPastEitherThresholdLeaves() {
        #expect(AutomaticDoorCrossing.between(350, 351, settings: settings).leaves)
        #expect(AutomaticDoorCrossing.between(700, 701, settings: settings).leaves)
        #expect(!AutomaticDoorCrossing.between(400, 600, settings: settings).leaves)
    }

    @Test func theFirstFrameAfterTheDoorLoadsFiresNothing() {
        let first = AutomaticDoorCrossing.between(nil, 10, settings: settings)
        #expect(first == AutomaticDoorCrossing())
    }

    @Test func aLockedFightingGroupExemptsTheDoorFromTheActivateLock() {
        #expect(AutomaticDoorCrossing.allowsPlayer(activateLocked: false, fightingLocked: false))
        #expect(!AutomaticDoorCrossing.allowsPlayer(activateLocked: true, fightingLocked: false))
        #expect(AutomaticDoorCrossing.allowsPlayer(activateLocked: true, fightingLocked: true))
    }
}
