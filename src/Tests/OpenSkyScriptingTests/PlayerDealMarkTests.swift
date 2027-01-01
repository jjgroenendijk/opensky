// `SetBribed`, `SetIntimidated`, and their reads: one mark with a last date.
// See docs/skyrim/dialogue/speech-checks.md#the-mark.

import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

struct PlayerDealMarkTests {
    private static func date(_ month: Int, _ day: Int, year: Int = 201) -> GameClock {
        GameClock(year: year, month: month, day: day, hour: 12)
    }

    @Test func anActorHoldsOneMarkAndAnyClearTakesItAway() {
        var state = ScriptedReferenceState()
        state.setDeal(.bribed, on: Self.date(8, 17))
        state.setDeal(.intimidated, on: Self.date(8, 18))
        #expect(state.deal(on: Self.date(8, 19)) == .intimidated)
        #expect(state.deal(on: Self.date(8, 20)) == nil)
        state.setDeal(nil, on: Self.date(8, 18))
        #expect(state == ScriptedReferenceState())
    }

    /// The game does not step to the next month, so the mark misses its second day.
    @Test func aMarkOfAMonthsLastDayEndsAtMidnight() {
        for (last, next) in [
            (Self.date(8, 31), Self.date(9, 1)), (Self.date(12, 31), Self.date(1, 1, year: 202))
        ] {
            var state = ScriptedReferenceState()
            state.setDeal(.bribed, on: last)
            #expect(state.deal(on: last) == .bribed)
            #expect(state.deal(on: next) == nil)
        }
    }
}
