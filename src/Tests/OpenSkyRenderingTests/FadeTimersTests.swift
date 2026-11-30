// The per-reference timed state of the CPU fade path: one step a frame, with how many
// frames ago the entry was last stepped.

@testable import OpenSkyRendering
import Testing

@MainActor
struct FadeTimersTests {
    private typealias Timers = FadeTimers<Int>

    private let key = Timers.Key(formID: 7, place: SIMD3(1, 2, 3))

    @Test func aNewEntryStepsWithNoLastState() {
        var timers = Timers()
        timers.advance(seconds: 0.25)
        let state = timers.state(for: key) { last, seconds in
            #expect(last == nil)
            #expect(seconds == 0.25)
            return 1
        }
        #expect(state == 1)
    }

    @Test func anEntryStepsOnceAFrame() {
        var timers = Timers()
        timers.advance(seconds: 0.1)
        _ = timers.state(for: key) { _, _ in 1 }
        let again = timers.state(for: key) { _, _ in
            Issue.record("the entry stepped twice in one frame")
            return 2
        }
        #expect(again == 1)
    }

    @Test func theStepHearsHowManyFramesAgoTheEntryWasStepped() {
        var timers = Timers()
        timers.advance(seconds: 0.1)
        _ = timers.state(for: key) { _, _ in 1 }
        timers.advance(seconds: 0.1)
        _ = timers.state(for: key) { last, _ in
            #expect(last?.last == 1)
            #expect(last?.framesSince == 1)
            return 2
        }
        timers.advance(seconds: 0.1)
        timers.advance(seconds: 0.1)
        timers.advance(seconds: 0.1)
        let late = timers.state(for: key) { last, _ in
            #expect(last?.framesSince == 3)
            return (last?.last ?? 0) + 1
        }
        #expect(late == 3)
    }

    @Test func aStepThatGivesNothingStoresNothing() {
        var timers = Timers()
        timers.advance(seconds: 0.1)
        #expect(timers.state(for: key) { _, _ in nil } == nil)
        let next = timers.state(for: key) { last, _ in
            #expect(last == nil)
            return 5
        }
        #expect(next == 5)
    }
}
