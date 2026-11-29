// The rectangle of a book page that the movie stage is drawn into.

import OpenSkyRendering
import Testing

struct BookPageTargetsTests {
    @Test func thePageTextRangeIsClampedToTheTarget() {
        let rect = BookPageTargets.textRect(uvMin: [-0.5, 0.1], uvMax: [0.9, 1.5])
        #expect(rect == SIMD4(0, 0.1, 0.9, 0.9))
    }

    @Test func noRangeOrAnEmptyOneTakesTheWholeTarget() {
        #expect(BookPageTargets.textRect(uvMin: nil, uvMax: nil) == SIMD4(0, 0, 1, 1))
        #expect(BookPageTargets.textRect(uvMin: [0.3, 0.3], uvMax: [0.3, 0.8]) == SIMD4(0, 0, 1, 1))
    }
}
