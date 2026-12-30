// How the wind and the fall move the density noise of the volumetric light.

@testable import OpenSkyRenderCore
import simd
import Testing

struct VolumetricLightDriftTests {
    private static let wind = WindState(direction: SIMD2(0, 1), speed: 0.5, meanderRange: 0)

    private static var look: VolumetricLightValues {
        var look = VolumetricLightValues()
        look.densitySize = 10
        look.densityWindSpeed = 15
        look.densityFallingSpeed = 0.3
        return look
    }

    /// One second moves at most 15 x 10 x 0.5 along the wind and 0.3 x 10 down; the random
    /// share averages a half.
    @Test func theNoiseFollowsTheWindAndFalls() {
        var drift = VolumetricLightDrift(seed: 7)
        for _ in 0 ..< 1000 {
            drift.advance(Self.look, wind: Self.wind, deltaTime: 0.1)
        }
        #expect(drift.offset.x == 0)
        #expect(abs(drift.offset.y - 3750) < 375)
        #expect(abs(drift.offset.z + 150) < 15)
    }

    @Test func aPausedWorldHoldsTheNoise() {
        var drift = VolumetricLightDrift(seed: 7)
        drift.advance(Self.look, wind: Self.wind, deltaTime: 0)
        #expect(drift == VolumetricLightDrift(seed: 7))
    }

    @Test func oneSeedGivesOnePath() {
        var first = VolumetricLightDrift(seed: 7)
        var second = VolumetricLightDrift(seed: 7)
        first.advance(Self.look, wind: Self.wind, deltaTime: 0.1)
        second.advance(Self.look, wind: Self.wind, deltaTime: 0.1)
        #expect(first == second)
    }
}
