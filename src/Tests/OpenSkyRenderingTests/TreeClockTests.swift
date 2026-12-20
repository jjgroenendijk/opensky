// The tree clock stalls on long frames and never makes the time up
// (docs/skyrim/world/trees.md#bones).

@testable import OpenSkyRendering
import Testing

struct TreeClockTests {
    @Test func aShortFrameMovesTheTreesByTheWorldTime() {
        var clock = TreeClock()
        clock.advance(worldTime: 0.02, frameTime: 0.02)
        #expect(clock.seconds == 0.02)
    }

    @Test func aFrameLongerThanTheBudgetLeavesTheTreesStill() {
        var clock = TreeClock(seconds: 3)
        clock.advance(worldTime: 0.87, frameTime: 0.87)
        clock.advance(worldTime: 0.036, frameTime: 0.036)
        #expect(clock.seconds == 3)
    }

    @Test func lostTimeIsNeverMadeUp() {
        var clock = TreeClock()
        clock.advance(worldTime: 0.5, frameTime: 0.5)
        clock.advance(worldTime: 0.016, frameTime: 0.016)
        #expect(clock.seconds == 0.016)
    }

    @Test func aPausedFrameMovesNothing() {
        var clock = TreeClock(seconds: 1)
        clock.advance(worldTime: 0, frameTime: 0.016)
        #expect(clock.seconds == 1)
    }

    @Test func theBudgetIsAtMostOneAndAHalfMilliseconds() {
        #expect(TreeClock.budget(frameTime: 0.001, treeCost: 0) == 0.0015)
        #expect(TreeClock.budget(frameTime: 0.034, treeCost: 0) > 0)
        #expect(TreeClock.budget(frameTime: 0.035, treeCost: 0) == 0)
        #expect(TreeClock.budget(frameTime: 0.036, treeCost: 0.002) > 0)
    }

    @Test func aTimeScaleMovesTheTreesByTheScaledTime() {
        var clock = TreeClock()
        clock.advance(worldTime: 0.04, frameTime: 0.02)
        #expect(clock.seconds == 0.04)
    }
}
