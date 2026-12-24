// The light level a target has, how long it is kept, and what detection and
// `GetLightLevel` make of it. Rules: docs/skyrim/ai/detection.md#light-level.

import OpenSkyFormatsESM
@testable import OpenSkyPerception
import OpenSkyPerceptionInterface
import simd
import Testing

struct DetectionLightTests {
    private let origin = SIMD3<Float>(0, 0, 0)
    private let settings = DetectionSettings.synthetic

    @Test func ambientAndDirectionalAddTheirPlainAverage() {
        let sample = DetectionLightSample(
            ambient: SIMD3(0.3, 0, 0), directional: SIMD3(0, 0.6, 0.3), pointLights: []
        )
        #expect(abs(sample.level(at: origin) - 40) < 1e-3)
    }

    @Test func aPointLightFallsOffWithTheSquareOfItsDistance() {
        let torch = DetectionPointLight(position: origin, radius: 200, colour: SIMD3(3, 0, 0))
        let broken = DetectionPointLight(position: origin, radius: 0, colour: SIMD3(9, 9, 9))
        let sample = DetectionLightSample(
            ambient: .zero, directional: .zero, pointLights: [torch, broken]
        )
        #expect(abs(sample.level(at: origin) - 100) < 1e-3)
        #expect(abs(sample.level(at: SIMD3(100, 0, 0)) - 75) < 1e-3)
        #expect(sample.level(at: SIMD3(250, 0, 0)) == 0)
    }

    @Test func badInputGivesAFiniteLevel() {
        let sample = DetectionLightSample(
            ambient: SIMD3(repeating: .nan), directional: .zero, pointLights: []
        )
        #expect(sample.level(at: origin) == 0)
    }

    @Test func thePlayerIsSampledTwiceASecondAndOthersEveryTwoSeconds() {
        var cache = DetectionLightCache()
        var light: Float = 10
        func level(_ actor: ReferenceKey, at time: Float) -> Float {
            cache.level(of: actor, at: time) { light }
        }
        let npc = ReferenceKey.generated(3)
        #expect(level(.player, at: 1) == 10)
        #expect(level(npc, at: 1) == 10)
        light = 60
        #expect(level(.player, at: 1.4) == 10)
        #expect(level(.player, at: 1.5) == 60)
        #expect(level(npc, at: 2.9) == 10)
        #expect(level(npc, at: 3) == 60)
        // A load turns the clock back.
        light = 20
        #expect(level(.player, at: 0) == 20)
    }

    @Test func theLevelIsWholeThenTripledThenLoweredAndHeld() {
        func adjusted(_ level: Float, nightEye: Bool = false, offset: Float = 25) -> Float {
            DetectionLightRule.adjusted(
                level, hasNightEye: nightEye, offset: offset, settings: settings
            )
        }
        #expect(adjusted(40.9) == 15)
        #expect(adjusted(40.9, nightEye: true) == 95)
        #expect(adjusted(10) == 0)
        #expect(adjusted(900) == 300)
        #expect(adjusted(.nan, offset: 0) == 0)
    }

    @Test func theOffsetIsTheSmallerOfTheSettingAndTheAmbientCap() {
        func offset(isExterior: Bool = false, cap: Float) -> Float {
            DetectionLightRule.offset(isExterior: isExterior, cap: cap, settings: settings)
        }
        #expect(offset(cap: .infinity) == 25)
        #expect(offset(cap: 10.8) == 10)
        #expect(offset(cap: -3) == 0)
        #expect(offset(isExterior: true, cap: 10) == 0)
    }

    /// 0 to 99 indoors and 0 to 150 outdoors, with nothing rounded.
    @Test func getLightLevelScalesTheLevelByThePlace() {
        func script(_ level: Float, isExterior: Bool) -> Float {
            DetectionLightRule.scriptLevel(
                level, isExterior: isExterior, cap: .infinity, settings: settings
            )
        }
        #expect(script(40.5, isExterior: true) == 20.25)
        #expect(abs(script(40.5, isExterior: false) - 15.5 * 0.33) < 1e-4)
        #expect(script(9000, isExterior: true) == 150)
        #expect(abs(script(9000, isExterior: false) - 99) < 1e-3)
    }
}
