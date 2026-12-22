// The engine's fade overlay: a fade out stays open at black, a fade in closes it, and a
// new fade goes on from the current cover (docs/skyrim/ui/fade-overlay.md).

@testable import OpenSkyRenderCore
import Testing

struct TransitionFadeTests {
    @Test func aFadeOutStaysOpenAtBlack() {
        var fade = TransitionFade()
        fade.fadeOut(length: FadeOverlayTimes.sleep)
        #expect(fade.isOpen)
        #expect(fade.cover == 0)
        fade.advance(0.35)
        #expect(abs(fade.cover - 0.5) < 0.001)
        #expect(!fade.isBlack)
        fade.advance(1)
        #expect(fade.isBlack)
        fade.advance(10)
        #expect(fade.isOpen)
    }

    @Test func aFadeInHoldsThenClosesTheOverlay() {
        var fade = TransitionFade()
        fade.cutToBlack()
        #expect(fade.isBlack)
        fade.fadeIn(hold: FadeOverlayTimes.mapOpenHold, length: FadeOverlayTimes.mapOpen)
        fade.advance(0.2)
        #expect(fade.cover == 1)
        fade.advance(0.025 + 0.2625)
        #expect(abs(fade.cover - 0.5) < 0.001)
        fade.advance(0.3)
        #expect(!fade.isOpen)
        #expect(fade.cover == 0)
    }

    @Test func aFadeInLeavesAClosedOverlayClosed() {
        var fade = TransitionFade()
        fade.fadeIn(length: 1)
        #expect(!fade.isOpen)
    }

    @Test func aNewFadeGoesOnFromTheCurrentCover() {
        var fade = TransitionFade()
        fade.cutToBlack()
        fade.fadeIn(length: 1)
        fade.advance(0.5)
        fade.fadeOut(length: 1)
        #expect(abs(fade.cover - 0.5) < 0.001)
        fade.advance(0.25)
        #expect(abs(fade.cover - 0.75) < 0.001)
        fade.advance(0.25)
        #expect(fade.isBlack, "half the cover takes half the time")
    }

    /// A 0.7 s fade in that takes over at 40 % black takes 0.28 s.
    @Test func aFadeInTakesOnlyTheShareThatIsLeft() {
        var fade = TransitionFade()
        fade.fadeOut(length: 1)
        fade.advance(0.4)
        fade.fadeIn(length: FadeOverlayTimes.sleep)
        fade.advance(0.27)
        #expect(fade.isOpen)
        fade.advance(0.011)
        #expect(!fade.isOpen)
    }

    @Test(arguments: [(hold: Float(0.75), left: Float(0.25)), (hold: 0.25, left: 0)])
    func aFadeThatInterruptsAnotherHoldsFromTheEarlierStart(hold: Float, left: Float) {
        var fade = TransitionFade()
        fade.fadeOut(length: 1)
        fade.advance(0.5)
        fade.fadeIn(hold: hold, length: 1)
        #expect(left == 0 || fade.cover == 1, "black while hold is left")
        fade.advance(left)
        #expect(abs(fade.cover - 0.5) < 0.001)
        fade.advance(0.25)
        #expect(abs(fade.cover - 0.25) < 0.001)
    }

    /// At exactly clear or black the overlay jumps to the new fade's start value.
    @Test func aFadeAtItsOwnEndStartsAnew() {
        var fade = TransitionFade()
        fade.fadeOut(hold: 1, length: 1)
        fade.advance(0.5)
        fade.fadeIn(hold: 1, length: 1)
        #expect(fade.cover == 1)
        fade.advance(0.75)
        #expect(fade.cover == 1, "the hold starts again")
        fade.fadeOut(length: 1)
        #expect(fade.cover == 0)
        fade.advance(0.5)
        #expect(abs(fade.cover - 0.5) < 0.001)
    }

    @Test func aFadeFromFullBlackHoldsItsWholeTime() {
        var fade = TransitionFade()
        fade.fadeOut(length: 0.5)
        fade.advance(5)
        fade.fadeIn(hold: 1.5, length: 1)
        fade.advance(1.5)
        #expect(fade.cover == 1)
        fade.advance(0.5)
        #expect(abs(fade.cover - 0.5) < 0.001)
    }

    @Test func theOverlayLaysBlackOverTheImageSpace() {
        var state = ImageSpaceState()
        #expect(!state.isFadeOverlayOpen)
        state.transitionFade.cutToBlack()
        #expect(state.isFadeOverlayOpen)
        #expect(state.current.fade.w == 1)
        #expect(state.current(withScreenFade: false).fade.w == 0)
        state.transitionFade.close()
        state.loadingCoverOpen = true
        #expect(state.isFadeOverlayOpen)
    }
}
