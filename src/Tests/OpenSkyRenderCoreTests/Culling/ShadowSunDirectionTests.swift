// The shadow views keep a copy of the sun's direction for 0.1 seconds under a still camera.

import OpenSkyRenderCore
import simd
import Testing

struct ShadowSunDirectionTests {
    private static let first = SIMD3<Float>(0, 0, -1)
    private static let second = SIMD3<Float>(0.1, 0, -0.995)

    @Test func aStillCameraKeepsTheCopyForATenthOfASecond() {
        var sun = ShadowSunDirection()
        #expect(sun.direction(of: Self.first, camera: .zero) == Self.first)
        sun.advance(seconds: 0.06)
        #expect(sun.direction(of: Self.second, camera: .zero) == Self.first)
        sun.advance(seconds: 0.06)
        #expect(sun.direction(of: Self.second, camera: .zero) == Self.second)
    }

    @Test func aMovingCameraFollowsTheSunAtOnce() {
        var sun = ShadowSunDirection()
        _ = sun.direction(of: Self.first, camera: .zero)
        sun.advance(seconds: 0.01)
        #expect(sun.direction(of: Self.second, camera: SIMD3(0.02, 0, 0)) == Self.second)
    }

    @Test func aRenderWithoutAClockGetsTheTrueDirection() {
        var sun = ShadowSunDirection()
        _ = sun.direction(of: Self.first, camera: .zero)
        #expect(sun.direction(of: Self.second, camera: .zero) == Self.second)
    }
}
