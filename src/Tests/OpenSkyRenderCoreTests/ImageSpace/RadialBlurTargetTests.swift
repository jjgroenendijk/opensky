// A use-target radial blur: the screen centre without a target, else the target's screen point
// (docs/skyrim/rendering/image-space.md#blur-effects).

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkyRenderCore
import simd
import Testing

struct RadialBlurTargetTests {
    /// Clip x and y are the world x and y; w is the world z.
    static let projection = float4x4(columns: (
        SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 0, 1), SIMD4(0, 0, 0, 0)
    ))

    @Test func aPointInFrontMapsToTheScreenWithYDown() {
        let centre = ImageSpaceRadialBlur.screenCentre(
            of: SIMD3(0.5, 0.5, 1), viewProjection: Self.projection
        )
        #expect(centre == SIMD2(0.75, 0.25))
    }

    @Test func aPointOffScreenClampsEachAxis() {
        let centre = ImageSpaceRadialBlur.screenCentre(
            of: SIMD3(-4, 0.2, 1), viewProjection: Self.projection
        )
        #expect(centre == SIMD2(0, 0.4))
    }

    @Test func aPointBehindTheCameraSnapsXToAnEdge() {
        let right = ImageSpaceRadialBlur.screenCentre(
            of: SIMD3(0.5, 0.5, -1), viewProjection: Self.projection
        )
        #expect(right == SIMD2(1, 0.25))
        let left = ImageSpaceRadialBlur.screenCentre(
            of: SIMD3(-3, 0, -1), viewProjection: Self.projection
        )
        #expect(left == SIMD2(0, 0.5))
    }

    @Test func onlyAUseTargetBlurTakesTheTarget() {
        var sample = ImageSpaceAdapterSample(
            time: 0, values: [.radialBlurStrength: 1], tint: nil, fade: nil,
            radialBlurCenter: SIMD2(0.5, 0.5), isFinished: false
        )
        sample.radialBlurTarget = SIMD3(1, 2, 3)
        let targeted = ImageSpaceParameters.neutral.applying(sample, strength: 1)
        #expect(targeted.radialBlur.target == SIMD3(1, 2, 3))
        sample.radialBlurTarget = nil
        #expect(ImageSpaceParameters.neutral.applying(sample, strength: 1).radialBlur.target == nil)
    }

    @Test func anActorTargetFollowsItsCentreAndKeepsTheLastWithoutOne() throws {
        let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
        var runtime = ImageSpaceModifierRuntime()
        try runtime.start(
            ImageSpaceRuntimeTests.brightnessRamp(), key: actor,
            target: ModifierTarget(actor: actor)
        )
        runtime.retarget { $0 == actor ? SIMD3(1, 2, 3) : nil }
        #expect(runtime.instances.first?.target == SIMD3(1, 2, 3))
        runtime.retarget { _ in nil }
        #expect(runtime.instances.first?.target == SIMD3(1, 2, 3))
        #expect(runtime.instances.first?.targetActor == actor)
    }

    @Test func aModelTargetCentresOnItsBoundsOnceTheyAreKnown() throws {
        let key = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
        var runtime = ImageSpaceModifierRuntime()
        try runtime.start(
            ImageSpaceRuntimeTests.brightnessRamp(), key: key,
            target: ModifierTarget(point: SIMD3(10, 20, 30), model: "fx\\blast.nif")
        )
        runtime.retarget { _ in nil } modelCentre: { _ in nil }
        #expect(runtime.instances.first?.target == SIMD3(10, 20, 30))
        runtime.retarget { _ in nil } modelCentre: { $0 == "fx\\blast.nif" ? SIMD3(0, 0, 64) : nil }
        #expect(runtime.instances.first?.target == SIMD3(10, 20, 94))
    }
}
