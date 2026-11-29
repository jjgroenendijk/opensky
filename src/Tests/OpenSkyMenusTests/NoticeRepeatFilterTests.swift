// The HUD's duplicate check: a notice whose text showed less than 5 s ago drops.

import OpenSkyFormatsSWF
@testable import OpenSkyMenus
import Testing

struct NoticeRepeatFilterTests {
    @Test func aRepeatInsideFiveSecondsDrops() {
        var filter = NoticeRepeatFilter()
        func admit(_ text: String, now: Double) -> Bool {
            filter.admit(text, now: now)
        }
        #expect(admit("Your hands are bound.", now: 0))
        #expect(!admit("Your hands are bound.", now: 1))
        #expect(!admit("Your hands are bound.", now: 4.9))
        #expect(admit("Your hands are bound.", now: 5))
    }

    /// The window counts from when the text last showed, not from the last try.
    @Test func dropsDoNotRestartTheWindow() {
        var filter = NoticeRepeatFilter()
        func admit(_ text: String, now: Double) -> Bool {
            filter.admit(text, now: now)
        }
        #expect(admit("a", now: 0))
        for second in 1 ... 4 {
            #expect(!admit("a", now: Double(second)))
        }
        #expect(admit("a", now: 5.5))
        #expect(!admit("a", now: 9))
    }

    @Test func otherTextsShowAtOnce() {
        var filter = NoticeRepeatFilter()
        func admit(_ text: String, now: Double) -> Bool {
            filter.admit(text, now: now)
        }
        #expect(admit("a", now: 0))
        #expect(admit("b", now: 0.1))
        #expect(!admit("a", now: 0.2))
    }

    /// With 8 newer notices of other texts, a new one shows but is not remembered.
    @Test func aFullMemoryShowsButForgetsTheNewText() {
        var filter = NoticeRepeatFilter()
        func admit(_ text: String, now: Double) -> Bool {
            filter.admit(text, now: now)
        }
        for index in 0 ..< NoticeRepeatFilter.memory {
            #expect(admit("n\(index)", now: Double(index) * 0.1))
        }
        #expect(admit("new", now: 1))
        #expect(admit("new", now: 1.5))
        // Past the window the oldest slot frees, so the text is remembered again.
        #expect(admit("late", now: 6))
        #expect(!admit("late", now: 6.5))
    }

    /// Holding Activate: the press, 60 repeats, and the release over 6 s put two notices up.
    @Test @MainActor
    func refusedInputsPutTheGamesNumberOfNoticesOnTheHUD() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        hud.tick(now: 0)
        hud.showNotification("Your hands are bound.")
        for repeatIndex in 1 ... 60 {
            hud.tick(now: Double(repeatIndex) * 0.1)
            hud.showNotification("Your hands are bound.")
        }
        hud.showNotification("Your hands are bound.")
        #expect(hud.shownNotifications == ["Your hands are bound.", "Your hands are bound."])
    }

    @Test func twoFiltersMatchWhenTheyShowedTheSameTextsAtTheSameTimes() {
        var first = NoticeRepeatFilter()
        var second = NoticeRepeatFilter()
        #expect(first == second)
        _ = first.admit("a", now: 1)
        #expect(first != second)
        _ = second.admit("a", now: 1)
        #expect(first == second)
        _ = second.admit("b", now: 2)
        #expect(first != second)
    }
}
