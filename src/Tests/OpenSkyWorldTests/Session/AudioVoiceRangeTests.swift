// The voice range test: a box of the limit on each axis around the listener.

@testable import OpenSkyWorld
import Testing

struct AudioVoiceRangeTests {
    @Test func aSpeakerInsideTheBoxIsInRangeEvenPastTheLimitDiagonally() {
        let corner = SIMD3<Float>(2900, 2900, 2900)
        #expect(AudioCoordinator.isInVoiceRange(corner, listener: .zero, limit: 3000))
    }

    @Test func aSpeakerAtOrPastTheLimitOnOneAxisIsTooFar() {
        let edge = SIMD3<Float>(0, -3000, 0)
        #expect(!AudioCoordinator.isInVoiceRange(edge, listener: .zero, limit: 3000))
        let past = SIMD3<Float>(100, 0, 3100)
        #expect(!AudioCoordinator.isInVoiceRange(past, listener: SIMD3(100, 0, 0), limit: 3000))
    }

    @Test func noLimitMeansAnyDistance() {
        #expect(AudioCoordinator.isInVoiceRange(SIMD3(1e6, 0, 0), listener: .zero, limit: nil))
    }
}
