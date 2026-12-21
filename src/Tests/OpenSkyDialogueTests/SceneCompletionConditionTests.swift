// Phase completion conditions: a phase that has them ends only when they pass
// (<https://ck.uesp.net/wiki/Scenes_Tab>, "End on conditions").

import Foundation
@testable import OpenSkyDialogue
@testable import OpenSkyDialogueInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyWorldState
import Testing

@MainActor
struct SceneCompletionConditionTests {
    /// Passing completion conditions end a phase while its timer still runs. The next
    /// frames stop the timer.
    @Test func completionConditionsEndAPhaseEarly() throws {
        let driver = try SceneDriver(SceneFixture.scene(waitEndsOnGate: true))
        try driver.start()
        _ = try driver.run(until: .actionStarted(1))
        driver.gate = 1
        #expect(try driver.frames(1) == [[.phaseCompleted(1, byConditions: true)]])
        // The end fragment was sent, so conditions that turn false again change nothing.
        driver.gate = 0
        #expect(try driver.run(until: .ended(.finished)).last == .ended(.finished))
    }

    /// A phase with completion conditions waits for them after its timer is done,
    /// as the Creation Kit's "End on conditions" choice does.
    @Test func aDoneTimerDoesNotEndAPhaseWithCompletionConditions() throws {
        let driver = try SceneDriver(SceneFixture.scene(waitEndsOnGate: true))
        try driver.start()
        _ = try driver.run(until: .actionCompleted(1))
        #expect(try driver.frames(20).allSatisfy(\.isEmpty))
        #expect(driver.state()?.phase == 1)
        driver.gate = 1
        #expect(try driver.frames(1) == [[.phaseCompleted(1, byConditions: true)]])
    }

    /// A phase with end conditions and no actions waits for the conditions.
    @Test func aPhaseWithOnlyEndConditionsWaitsForThem() throws {
        let driver = try SceneDriver(SceneFixture.waitScene())
        try driver.start()
        _ = try driver.run(until: .phaseStarted(0))
        #expect(try driver.frames(20).allSatisfy(\.isEmpty))
        driver.gate = 1
        #expect(try driver.frames(4) == [
            [.phaseCompleted(0, byConditions: true)], [], [.ending(.finished)],
            [.ended(.finished)]
        ])
    }

    /// An action that runs past its last phase is stopped in the next phase's action step.
    @Test func aLeftOverActionStopsInTheNextPhase() throws {
        let driver = try SceneDriver(SceneFixture.scene(waitEndsOnGate: true))
        driver.gate = 1
        try driver.start()
        _ = try driver.run(until: .phaseCompleted(1, byConditions: true))
        #expect(driver.state()?.isRunning(1) == true)
        driver.gate = 2
        _ = try driver.run(until: .phaseCompleted(2, byConditions: false))
        #expect(driver.state()?.isRunning(1) == false)
    }
}
