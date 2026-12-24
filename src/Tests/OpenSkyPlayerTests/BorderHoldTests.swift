// The border region rule on synthetic outlines.

@testable import OpenSkyPlayer
import simd
import Testing

struct BorderHoldTests {
    private static let square: [[SIMD2<Float>]] = [[
        SIMD2(0, 0), SIMD2(100, 0), SIMD2(100, 100), SIMD2(0, 100)
    ]]

    @Test func anActorOutsideGoesBackToItsLastGoodPlace() {
        var hold = BorderHold(outlines: Self.square)
        let inside = hold.check(feet: SIMD3(99, 50, 10), isSupported: true, dt: 0.1)
        #expect(inside == BorderCheck())
        let walked = hold.check(feet: SIMD3(101, 52, 12), isSupported: true, dt: 0.1)
        #expect(walked.place == SIMD3(99, 50, 10))
        // In the air the height of the jump stays.
        let jumped = hold.check(feet: SIMD3(130, 52, 60), isSupported: false, dt: 0.1)
        #expect(jumped.place == SIMD3(99, 50, 60))
    }

    @Test func withoutALastGoodPlaceNothingMovesTheActor() {
        var hold = BorderHold(outlines: Self.square)
        let first = hold.check(feet: SIMD3(150, 50, 0), isSupported: true, dt: 0.1)
        #expect(first.place == nil && first.showsNotice)
        var open = BorderHold(outlines: [])
        #expect(open.check(feet: SIMD3(150, 50, 0), isSupported: true, dt: 0.1) == BorderCheck())
    }

    /// One line at once, then one again after more than 5 seconds of pushing.
    @Test func theNoticeRepeatsAboutEveryFiveSeconds() {
        var hold = BorderHold(outlines: Self.square)
        _ = hold.check(feet: SIMD3(50, 50, 0), isSupported: true, dt: 0.25)
        let shown = (0 ..< 42).filter { _ in
            hold.check(feet: SIMD3(101, 50, 0), isSupported: true, dt: 0.25).showsNotice
        }
        #expect(shown == [0, 21])
    }

    @Test func aConcaveOutlineCountsItsNotch() {
        let notched: [SIMD2<Float>] = [
            SIMD2(0, 0), SIMD2(100, 0), SIMD2(100, 100), SIMD2(60, 100),
            SIMD2(60, 40), SIMD2(40, 40), SIMD2(40, 100), SIMD2(0, 100)
        ]
        #expect(BorderHold.contains(SIMD2(20, 80), outline: notched))
        #expect(!BorderHold.contains(SIMD2(50, 80), outline: notched))
    }
}
