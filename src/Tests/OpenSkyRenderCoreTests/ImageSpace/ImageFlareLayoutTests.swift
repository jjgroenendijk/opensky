// The target sizes and the pass order of the image-based lens flare.

import OpenSkyRenderCore
import Testing

struct ImageFlareLayoutTests {
    @Test func theTargetsNarrowWhileTheHeightStaysAQuarter() {
        let layout = ImageFlareLayout(width: 1920, height: 1080)
        #expect(layout.quarter == .init(width: 480, height: 270))
        #expect(layout.near == .init(width: 120, height: 270))
        #expect(layout.far == .init(width: 60, height: 270))
    }

    @Test func aTinyFrameKeepsOneTexel() {
        let layout = ImageFlareLayout(width: 8, height: 2)
        #expect(layout.quarter == .init(width: 2, height: 1))
        #expect(layout.near == .init(width: 1, height: 1))
        #expect(layout.far == .init(width: 1, height: 1))
    }

    @Test func theNearChainBlursAcrossFirstAndTheFarChainDownFirst() {
        let near = ImageFlareLayout.blurOrder(far: false)
        let far = ImageFlareLayout.blurOrder(far: true)
        #expect(near == [
            .nearBlurAcross, .nearBlurDown, .nearBlurAcross, .nearBlurDown, .nearBlurAcross,
            .nearBlurDown
        ])
        #expect(far.count == 6)
        #expect(far.first == .farBlurDown)
        #expect(far.last == .farBlurAcross)
    }

    @Test func everyStepNamesItsKernel() {
        #expect(ImageFlareStep.quarter.kernel == "imageFlareQuarter")
        #expect(Set(ImageFlareStep.allCases.map(\.kernel)).count == 10)
    }

    @Test func theFlareAloneTurnsTheCompositeOn() {
        var settings = PostEffectSettings()
        #expect(!settings.isActive)
        settings.imageFlare = true
        #expect(settings.isActive)
    }
}
