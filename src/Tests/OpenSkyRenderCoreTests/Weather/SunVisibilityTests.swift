import OpenSkyRenderCore
import Testing

struct SunVisibilityTests {
    @Test func risesAtFourPerSecondToTheTarget() {
        var visibility = SunVisibility()
        visibility.advance(hidden: 0, minimum: 0.25, seconds: 0.1)
        #expect(abs(visibility.value - 0.4) < 1e-5)
        visibility.advance(hidden: 0, minimum: 0.25, seconds: 1)
        #expect(visibility.value == 1)
    }

    @Test func halfHiddenAimsAtAQuarter() {
        var visibility = SunVisibility(value: 1)
        visibility.advance(hidden: 0.4, minimum: 0.25, seconds: 1)
        // (1 - 0.4)^2 = 0.36.
        #expect(abs(visibility.value - 0.36) < 1e-5)
        #expect(visibility.showsGlare(minimum: 0.25))
    }

    @Test func aTargetBelowTheMinimumFadesOut() {
        var visibility = SunVisibility(value: 1)
        visibility.advance(hidden: 0.6, minimum: 0.25, seconds: 0.125)
        #expect(abs(visibility.value - 0.5) < 1e-5)
        visibility.advance(hidden: 1, minimum: 0.25, seconds: 1)
        #expect(visibility.value == 0)
        #expect(!visibility.showsGlare(minimum: 0.25))
    }
}

extension SunVisibilityTests {
    @Test func aLowerTargetIsTakenAtOnce() {
        var visibility = SunVisibility(value: 1)
        visibility.advance(hidden: 0.4, minimum: 0.25, seconds: 0.01)
        #expect(abs(visibility.value - 0.36) < 1e-5)
    }

    @Test func aFallPastTheMinimumHidesTheGlareAtOnce() {
        var visibility = SunVisibility(value: 0.3)
        visibility.advance(hidden: 1, minimum: 0.25, seconds: 0.02)
        #expect(visibility.value == 0)
    }
}
