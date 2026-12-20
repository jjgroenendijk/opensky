// Which modifier's depth of field the frame uses, and the use-target distance
// (docs/skyrim/formats/image-spaces.md#depth-of-field).

import OpenSkyFormatsESM
@testable import OpenSkyRenderCore
import Testing

struct DepthOfFieldChoiceTests {
    private static func sample(
        strength: Float, distance: Float = 500, range: Float = 900, flags: UInt8 = 0x02,
        usesTarget: Bool = false
    ) -> ImageSpaceAdapterSample {
        var sample = ImageSpaceAdapterSample(
            time: 0,
            values: [
                .depthOfFieldStrength: strength, .depthOfFieldDistance: distance,
                .depthOfFieldRange: range
            ],
            tint: nil, fade: nil, radialBlurCenter: nil, isFinished: false
        )
        sample.depthOfFieldFlags = flags
        sample.depthOfFieldUsesTarget = usesTarget
        return sample
    }

    private static var baseline: ImageSpaceParameters {
        var base = ImageSpaceParameters()
        base.depthOfField = SIMD3(0.9, 0, 10000)
        base.depthOfFieldBlurRadius = 5
        return base
    }

    @Test func theLargestScaledStrengthWinsWholeOverTheBaseline() {
        var result = Self.baseline
        result.chooseDepthOfField([
            (Self.sample(strength: 0.8, distance: 100), 0.5),
            (Self.sample(strength: 0.5, distance: 200, flags: 0x85), 1)
        ])
        #expect(result.depthOfField == SIMD3(0.5, 200, 900))
        #expect(result.depthOfFieldSides == .front)
        #expect(result.depthOfFieldKeepsSkySharp)
        #expect(result.depthOfFieldFocusesCentre)
        #expect(result.depthOfFieldBlurRadius == 3)
    }

    @Test func aTieKeepsTheFirst() {
        var result = Self.baseline
        result.chooseDepthOfField([
            (Self.sample(strength: 0.5, distance: 100), 1),
            (Self.sample(strength: 0.5, distance: 200), 1)
        ])
        #expect(result.depthOfField.y == 100)
    }

    @Test func withNoModifierStrengthTheBaselineStays() {
        var result = Self.baseline
        result.chooseDepthOfField([(Self.sample(strength: 0.5), 0)])
        #expect(result == Self.baseline)
    }

    @Test func aTargetSetsTheDistanceAndTheRange() {
        var result = ImageSpaceParameters()
        var targeted = Self.sample(strength: 1, usesTarget: true)
        targeted.depthOfFieldTarget = SIMD3(300, 400, 0)
        result.chooseDepthOfField([(targeted, 1)])
        let resolved = result.resolvingDepthOfFieldTarget(camera: .zero)
        #expect(resolved.depthOfField == SIMD3(1, 500, 500))
    }

    @Test func withoutATargetTheDistanceIs0AndTheRange1() {
        var result = ImageSpaceParameters()
        result.chooseDepthOfField([(Self.sample(strength: 1, usesTarget: true), 1)])
        #expect(result.resolvingDepthOfFieldTarget(camera: .zero).depthOfField == SIMD3(1, 0, 1))
    }
}
