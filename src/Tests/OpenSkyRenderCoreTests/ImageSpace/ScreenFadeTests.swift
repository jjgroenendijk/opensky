// `Game.FadeOutGame`'s fader: the wait, the fade, the colour, and how it lays over
// the image space (<https://ck.uesp.net/wiki/FadeOutGame_-_Game>).

@testable import OpenSkyRenderCore
import simd
import Testing

struct ScreenFadeTests {
    @Test func aFadeOutWaitsThenCoversOverItsDuration() {
        var fade = ScreenFade()
        fade.start(fadingOut: true, black: true, delay: 1, duration: 2)
        #expect(fade.cover == 0)
        fade.advance(1)
        #expect(fade.cover == 0)
        fade.advance(1)
        #expect(abs(fade.cover - 0.5) < 0.0001)
        #expect(fade.isOpen)
        fade.advance(0.9)
        #expect(abs(fade.cover - 0.95) < 0.0001)
        // The overlay closes when the fade ends, so the frame shows again at once.
        fade.advance(5)
        #expect(fade.cover == 0)
        #expect(!fade.isRunning)
        #expect(!fade.isOpen)
        #expect(fade.fade == SIMD4(0, 0, 0, 0))
    }

    @Test func aFadeStartedDuringAnotherGoesOnFromItsCover() {
        var fade = ScreenFade()
        fade.start(fadingOut: true, black: true, delay: 0, duration: 2)
        fade.advance(1)
        fade.start(fadingOut: false, black: true, delay: 0, duration: 2)
        #expect(abs(fade.cover - 0.5) < 0.0001)
        fade.advance(0.5)
        #expect(abs(fade.cover - 0.25) < 0.0001)
        fade.advance(0.5)
        #expect(!fade.isOpen, "half the cover takes half the time")
    }

    @Test func aWaitThatInterruptsAFadeCountsFromTheEarlierStart() {
        var fade = ScreenFade()
        fade.start(fadingOut: true, black: true, delay: 0, duration: 2)
        fade.advance(1)
        fade.start(fadingOut: false, black: true, delay: 1.5, duration: 1)
        #expect(fade.cover == 1, "covered while the wait is left")
        fade.advance(0.5)
        #expect(abs(fade.cover - 0.5) < 0.0001)
        fade.advance(0.25)
        #expect(abs(fade.cover - 0.25) < 0.0001)
    }

    @Test func aFadeDuringAWaitStartsAnew() {
        var fade = ScreenFade()
        fade.start(fadingOut: true, black: true, delay: 2, duration: 1)
        fade.advance(1)
        fade.start(fadingOut: false, black: true, delay: 0, duration: 1)
        #expect(fade.cover == 1)
        fade.advance(0.5)
        #expect(abs(fade.cover - 0.5) < 0.0001)
    }

    @Test func aFadeInShowsTheColourDuringItsWait() {
        var fade = ScreenFade()
        fade.start(fadingOut: false, black: false, delay: 2, duration: 1)
        #expect(fade.cover == 1)
        #expect(fade.colour == SIMD3(repeating: 1))
        fade.advance(2.5)
        #expect(abs(fade.cover - 0.5) < 0.0001)
        fade.advance(1)
        #expect(fade.cover == 0)
    }

    /// A fade with no duration never runs: the overlay stays open at its start, clear for a
    /// fade out and covered for a fade in, until a later fade ends.
    @Test func noDurationHoldsTheOverlayOpenAtItsStart() {
        var fade = ScreenFade()
        fade.start(fadingOut: true, black: true, delay: 0.5, duration: 0)
        fade.advance(10)
        #expect(fade.cover == 0)
        #expect(fade.isOpen)
        fade.start(fadingOut: false, black: true, delay: -.infinity, duration: .nan)
        fade.advance(10)
        #expect(fade.cover == 1)
        #expect(fade.isOpen)
        fade.start(fadingOut: false, black: true, delay: 0, duration: 1)
        #expect(fade.cover == 1, "a fade in goes on from the held colour")
        fade.advance(1)
        #expect(fade.cover == 0)
        #expect(!fade.isOpen)
    }

    @Test func theFadeLaysOverTheModifiersUnlessALoadingScreenShows() {
        var state = ImageSpaceState()
        state.screenFade.start(fadingOut: true, black: false, delay: 0, duration: 1)
        state.screenFade.advance(1 - 1 / 1024)
        #expect(state.current.fade.x == 1)
        #expect(state.current.fade.w > 0.99)
        #expect(state.current(withScreenFade: false).fade.w == 0)
    }
}
