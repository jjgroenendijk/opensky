// Which shadow lights get views, and how they fade
// (docs/skyrim/rendering/shadows.md#the-lit-share).

import Foundation
import OpenSkyRenderCore
import simd
import Testing

struct PointShadowMathTests {
    @Test func theNearestLightsBySphereWin() {
        let viewer = SIMD3<Float>(0, 0, 0)
        let picked = PointShadowMath.pick(
            [
                PointShadowCandidate(index: 0, position: SIMD3(2000, 0, 0), radius: 100),
                PointShadowCandidate(index: 1, position: SIMD3(600, 0, 0), radius: 700),
                PointShadowCandidate(index: 2, position: SIMD3(300, 0, 0), radius: 100),
                PointShadowCandidate(index: 3, position: SIMD3(9000, 0, 0), radius: 100)
            ],
            viewer: viewer, limit: 2
        )
        #expect(picked == [1, 2])
        #expect(PointShadowMath.pick(
            [PointShadowCandidate(index: 3, position: SIMD3(9000, 0, 0), radius: 100)],
            viewer: viewer
        ).isEmpty)
    }

    /// Indoors, 1500 units from the camera keeps almost all; 2900 keeps about 42 %.
    @Test func aShadowLightFadesWithTheShadowDistance() {
        let near = PointShadowMath.fade(distance: 1500, shadowDistance: 3000)
        #expect(abs(near - (1 - pow(0.5, 16))) < 1e-6)
        let far = PointShadowMath.fade(distance: 2900, shadowDistance: 3000)
        #expect(abs(far - 0.42) < 0.01)
        #expect(PointShadowMath.fade(distance: 4000, shadowDistance: 3000) == 0)
        #expect(PointShadowMath.fade(distance: 4000, shadowDistance: 0) == 1)
    }

    /// The cut is `distance^2 - radius^2 < D^2`; Never Fades skips it, the frustum does not.
    @Test func theShadowDistanceAndTheFrustumCutTheLights() {
        let lights = [
            PointShadowCandidate(index: 0, position: SIMD3(3100, 0, 0), radius: 1000),
            PointShadowCandidate(index: 1, position: SIMD3(3100, 0, 0), radius: 100),
            PointShadowCandidate(
                index: 2,
                position: SIMD3(9000, 0, 0),
                radius: 100,
                neverFades: true
            ),
            PointShadowCandidate(index: 3, position: SIMD3(100, 0, 0), radius: 100)
        ]
        let picked = PointShadowMath.pick(lights, viewer: .zero, shadowDistance: 3000) {
            $0.index != 3
        }
        #expect(picked == [0, 2])
    }
}
