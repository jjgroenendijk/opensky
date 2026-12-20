// The order of script weather calls: `ForceActive` and `SetActive`, with and without the
// override, a request that waits for the running transition, accelerate, and the
// override's end (docs/skyrim/sky/weather.md#scripts). Synthetic fixtures only.

import OpenSkyFormatsESM
@testable import OpenSkyWeather
import OpenSkyWorldInterface
import Testing

struct WeatherScriptRequestTests {
    private let first = FormID(0x100)
    private let second = FormID(0x200)

    private func system(volatility: UInt8? = 50) throws -> WeatherSystem {
        try WeatherSystem(
            store: WeatherRuntimeTests.store(volatility: volatility), worldspaceFormID: 0x500
        )
    }

    @Test func aTransitionTakesTheGameLengthWithItsFloor() {
        #expect(WeatherSystem.transitionHours(delta: 0) == 0.01)
        #expect(abs(WeatherSystem.transitionHours(delta: 1) - 0.25) < 1e-6)
        #expect(abs(WeatherSystem.transitionHours(delta: 125.0 / 255) - 0.1276) < 1e-4)
    }

    @Test func forceActiveWithTheOverridePutsTheWeatherInAtOnce() throws {
        let sky = try system()
        sky.scriptForce(second, override: true)
        sky.update(hour: 12)
        #expect(sky.currentWeatherID == second)
        #expect(sky.transitionFraction == 1)
        #expect(sky.forced == second)
    }

    @Test func forceActiveWithoutTheOverrideClearsIt() throws {
        let sky = try system()
        sky.scriptForce(second, override: true)
        sky.scriptForce(first, override: false)
        sky.update(hour: 12)
        #expect(sky.forced == nil)
        #expect(sky.currentWeatherID == first)
    }

    @Test func setActiveStartsOnTheNextUpdate() throws {
        let sky = try system()
        sky.scriptForce(first, override: true)
        sky.scriptSet(second, override: true, accelerate: false)
        #expect(sky.currentWeatherID == first)
        sky.update(hour: 12)
        #expect(sky.currentWeatherID == second)
        #expect(sky.outgoingWeatherID == first)
        #expect(sky.transitionFraction == 0)
    }

    @Test func aRequestDuringATransitionWaitsForItsEnd() throws {
        let sky = try system()
        sky.scriptForce(first, override: true)
        sky.scriptSet(second, override: true, accelerate: false)
        sky.update(hour: 12)
        sky.scriptSet(first, override: true, accelerate: false)
        sky.update(hour: 12, elapsedGameHours: 0.1)
        #expect(sky.currentWeatherID == second, "the running transition goes on")
        #expect(sky.transitionFraction > 0 && sky.transitionFraction < 1)
        // 0x200 fades over 0.25 game hours; the waiting request starts once it ends.
        sky.update(hour: 12, elapsedGameHours: 0.2)
        #expect(sky.currentWeatherID == first)
        #expect(sky.outgoingWeatherID == second)
    }

    @Test func theLastOverrideRequestWins() throws {
        let sky = try system()
        sky.scriptForce(first, override: true)
        sky.scriptSet(second, override: true, accelerate: false)
        sky.scriptSet(first, override: true, accelerate: false)
        sky.update(hour: 12)
        #expect(sky.currentWeatherID == first)
        #expect(sky.transitionFraction == 1)
    }

    @Test func forceActiveDropsAWaitingRequest() throws {
        let sky = try system()
        sky.scriptForce(first, override: false)
        sky.scriptSet(second, override: false, accelerate: false)
        sky.scriptForce(first, override: false)
        sky.update(hour: 12, elapsedGameHours: 1)
        #expect(sky.currentWeatherID == first)
        #expect(sky.pendingBaseWeather == nil)
    }

    @Test func theOverrideWinsOverABaseRequest() throws {
        let sky = try system()
        sky.scriptForce(first, override: true)
        sky.scriptSet(second, override: false, accelerate: false)
        sky.update(hour: 12, elapsedGameHours: 1)
        #expect(sky.currentWeatherID == first)
        #expect(sky.pendingBaseWeather == second)
    }

    @Test func accelerateSpeedsUpOnlyTheRunningTransition() throws {
        let sky = try system()
        sky.transitionAcceleration = 16
        sky.scriptForce(first, override: true)
        sky.scriptSet(second, override: true, accelerate: false)
        sky.update(hour: 12)
        sky.update(hour: 12, elapsedGameHours: 0.025)
        let before = sky.transitionFraction
        sky.scriptSet(first, override: true, accelerate: true)
        sky.update(hour: 12, elapsedGameHours: 0.005)
        // 0.005 h of a 0.25 h fade is 0.02 of progress; 17 times faster is 0.34.
        #expect(abs(sky.transitionFraction - (before + 0.34)) < 1e-3)
        sky.update(hour: 12, elapsedGameHours: 0.01)
        #expect(sky.currentWeatherID == first, "the waiting request starts after the end")
        sky.update(hour: 12, elapsedGameHours: 0.029)
        #expect(sky.transitionFraction < 1, "the next weather fades at the normal speed")
    }

    @Test func anAccelerateWithNoTransitionChangesNothing() throws {
        let sky = try system()
        sky.scriptForce(first, override: true)
        sky.scriptSet(second, override: true, accelerate: true)
        sky.update(hour: 12)
        sky.update(hour: 12, elapsedGameHours: 0.125)
        #expect(abs(sky.transitionFraction - 0.5) < 1e-3)
    }

    @Test func aScriptOverrideEndsAfterTheClimateHoldTime() throws {
        let sky = try system(volatility: 50)
        let hold = try #require(sky.overrideHoldHours)
        #expect(abs(hold - 18.6863) < 1e-3)
        sky.scriptForce(second, override: true)
        sky.update(hour: 12, elapsedGameHours: hold - 0.5)
        #expect(sky.forced == second)
        sky.update(hour: 12, elapsedGameHours: 1)
        #expect(sky.forced == nil)
    }

    @Test func aDebugForcedWeatherHolds() throws {
        let sky = try system(volatility: 50)
        sky.forceWeather(second, transition: .instant)
        sky.update(hour: 12, elapsedGameHours: 30)
        #expect(sky.forced == second)
    }

    @Test func releaseOverrideChoosesAgainWithATransition() throws {
        let sky = try system(volatility: 0)
        sky.scriptForce(second, override: true)
        sky.scriptReleaseOverride()
        #expect(sky.forced == nil)
        sky.update(hour: 12)
        #expect(sky.forced == nil)
        #expect(sky.currentWeatherID != nil)
    }
}
