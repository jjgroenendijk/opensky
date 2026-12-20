// A placed light fades by the camera's distance to its sphere (docs/skyrim/formats/lighting.md).

import OpenSkyRenderCore
import Testing

struct PointLightFadeTests {
    private let fade = PointLightFade(distances: SIMD2(1000, 2000))

    @Test func aNearLightShowsFully() {
        #expect(fade.share(light: SIMD3(500, 0, 0), radius: 100, camera: .zero) == 1)
    }

    @Test func aLightPastTheEndIsOff() {
        #expect(fade.share(light: SIMD3(3000, 0, 0), radius: 100, camera: .zero) == 0)
    }

    @Test func theFadeRunsOverTheSquaredDistances() {
        // 1500^2 - 0 = 2.25e6: (2.25e6 - 1e6) / (4e6 - 1e6) = 0.4167 of the way.
        let share = fade.share(light: SIMD3(1500, 0, 0), radius: 0, camera: .zero)
        #expect(abs(share - (1 - 1.25 / 3)) < 1.0e-4)
    }

    @Test func zeroDistancesTakeTheDefault() {
        #expect(PointLightFade(distances: .zero) == PointLightFade(distances: nil))
        #expect(PointLightFade(distances: nil).start == PointLightFade.defaultDistances.x)
    }
}
