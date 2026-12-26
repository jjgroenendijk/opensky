// The radial blur's taps: more of them make the streak smoother, never longer
// (docs/skyrim/rendering/image-space.md#blur-effects).

@testable import OpenSkyRendering
import Testing

@MainActor
struct RadialBlurTapsTests {
    @Test(arguments: [(level: 0, taps: 2), (level: 1, taps: 6), (level: 2, taps: 10)])
    func theLastTapLiesAtTheFullReach(level: Int, taps: Int) {
        #expect(ImageSpaceMotion.radialTaps(level: level) == taps)
        let step = ImageSpaceMotion.radialStep(taps: taps)
        #expect(abs(step * Float(taps) - 1) < 1e-6)
    }
}
