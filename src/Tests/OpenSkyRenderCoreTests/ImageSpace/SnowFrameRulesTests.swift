// The snow subsurface pass runs only for a frame with snow it can read, and the composite
// adds no snow light without fog and ambient occlusion.

import OpenSkyRenderCore
import Testing

struct SnowFrameRulesTests {
    private static func runs(
        enabled: Bool = true, improved: Bool = true, snow: Bool = true, depth: Bool = true
    ) -> Bool {
        var settings = PostEffectSettings()
        settings.snowSubsurface = enabled
        return SnowFrameRules.runsSubsurface(
            settings: settings, improvedSnow: improved, sceneHasSnow: snow, readsDepth: depth
        )
    }

    @Test func thePassNeedsItsSwitchImprovedSnowSnowAndADepth() {
        #expect(Self.runs())
        #expect(!Self.runs(enabled: false))
        #expect(!Self.runs(improved: false))
        #expect(!Self.runs(snow: false))
        #expect(!Self.runs(depth: false))
    }

    @Test func theCompositeAddsSnowLightOnlyWithFogOrOcclusion() {
        #expect(SnowFrameRules.compositeAddsSnow(fogged: true, ambientOcclusion: false))
        #expect(SnowFrameRules.compositeAddsSnow(fogged: false, ambientOcclusion: true))
        #expect(!SnowFrameRules.compositeAddsSnow(fogged: false, ambientOcclusion: false))
    }

    @Test func theSubsurfacePassAloneNeedsNoComposite() {
        var settings = PostEffectSettings()
        settings.snowSubsurface = true
        #expect(!settings.isActive)
        settings.snowSparkles = true
        #expect(settings.isActive)
    }
}
