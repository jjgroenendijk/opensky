// The game's wait counters: whole milliseconds, a day at most, 166 ms an update, and
// thousandths of a game day (docs/skyrim/ui/main-menu.md#title-timing).

import Foundation
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusWaitRulesTests {
    @Test func aWaitCutsToWholeMillisecondsAndADay() {
        #expect(PapyrusWaitRules.realWait(seconds: 0.0019) == 0.001)
        #expect(PapyrusWaitRules.realWait(seconds: 0.0004) == nil)
        #expect(PapyrusWaitRules.realWait(seconds: 0) == nil)
        #expect(PapyrusWaitRules.realWait(seconds: -2) == nil)
        #expect(PapyrusWaitRules.realWait(seconds: 200_000) == 86400)
    }

    @Test func oneUpdateCountsAtMost166Milliseconds() {
        #expect(PapyrusWaitRules.countedSeconds(0.05) == 0.05)
        #expect(PapyrusWaitRules.countedSeconds(0.5) == 0.166)
        #expect(PapyrusWaitRules.countedSeconds(-1) == 0)
        #expect(PapyrusWaitRules.countedSeconds(.nan) == 0)
        #expect(PapyrusWaitRules.clockSeconds(frame: 1 / 60) == 0.016)
        #expect(PapyrusWaitRules.clockSeconds(frame: 0.02) == 0.02)
        #expect(PapyrusWaitRules.clockSeconds(frame: 0.0009) == 0)
        #expect(PapyrusWaitRules.clockSeconds(frame: .nan) == 0)
    }

    @Test func gameTimeCountsWholeThousandthsOfADay() {
        #expect(PapyrusWaitRules.gameDayThousandths(days: 3.042_07) == 3042)
        #expect(PapyrusWaitRules.gameDayThousandths(days: 0.000_9) == 0)
    }

    @Test func aWaitOfNothingReturnsAtOnce() {
        for function in ["Wait", "WaitMenuMode", "WaitGameTime"] {
            let (runtime, handle) = runtime(function, duration: 0)
            let scheduler = PapyrusScheduler(runtime: runtime, fixedStepSeconds: 1)
            scheduler.schedule(runtime.invoke("Run", on: handle))
            #expect(scheduler.pendingCount == 0)
            let outcomes = scheduler.tick()
            #expect(PapyrusTestSupport.value(outcomes.first ?? .completed(.none)) == .integer(5))
        }
    }

    @Test func aGameTimeWaitEndsOnTheThousandthItCutsTo() {
        let (runtime, handle) = runtime("WaitGameTime", duration: 1)
        let scheduler = PapyrusScheduler(runtime: runtime, fixedStepSeconds: 0)
        let start = 3.000_4 * GameClock.secondsPerDay
        _ = scheduler.tick(gameClock: GameClock(totalGameSeconds: start))
        scheduler.schedule(runtime.invoke("Run", on: handle))
        // The end is trunc(3,042.07) = 3,042, so day 3.0420 ends it, before a full hour.
        let early = 3.041_9 * GameClock.secondsPerDay
        #expect(scheduler.tick(gameClock: GameClock(totalGameSeconds: early)).isEmpty)
        let due = 3.042_0 * GameClock.secondsPerDay
        #expect(scheduler.tick(gameClock: GameClock(totalGameSeconds: due)).count == 1)
    }

    @Test func aStalledFrameAddsOnly166MillisecondsToAWait() {
        let (runtime, handle) = runtime("Wait", duration: 0.3)
        let world = PapyrusWorldRuntime(runtime: runtime, fixedStepSeconds: 0.1)
        world.scheduler.schedule(runtime.invoke("Run", on: handle))
        world.scriptEvents.advance(delta: 2)
        #expect(world.scheduler.pendingCount == 1)
    }

    private func runtime(
        _ function: String, duration: Float
    ) -> (PapyrusRuntime, PapyrusObjectHandle) {
        let run = PexFixture.runtimeFunction(
            returnType: "Int",
            instructions: [
                PapyrusTestSupport.instruction(
                    .callStatic, .identifier("Utility"), .identifier(function),
                    .identifier("::nonevar"), .integer(1), .float(duration)
                ),
                PapyrusTestSupport.instruction(.returnValue, .integer(5))
            ]
        )
        let script = PexFixture.runtimeObject(
            name: "WaitRule\(function)",
            states: [PapyrusTestSupport.state(functions: [("Run", run)])]
        )
        return PapyrusTestSupport.runtime(
            objects: [script], nativeDispatch: PapyrusNativeFunctions.standardRegistry
        )
    }

    @Test func anUpdateIntervalIsWholeMillisecondsFrom33ToOneDay() {
        #expect(PapyrusWaitRules.updateIntervalSeconds(0) == 0.033)
        #expect(PapyrusWaitRules.updateIntervalSeconds(-5) == 0.033)
        #expect(PapyrusWaitRules.updateIntervalSeconds(.nan) == 0.033)
        #expect(PapyrusWaitRules.updateIntervalSeconds(0.01) == 0.033)
        #expect(PapyrusWaitRules.updateIntervalSeconds(1.2345) == 1.234)
        #expect(PapyrusWaitRules.updateIntervalSeconds(1e9) == 86400)
    }
}
