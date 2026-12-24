// The pass a sky static's shape draws in, by its fade.

import OpenSkyRenderCore
import Testing

struct SkyStaticPassTests {
    @Test(arguments: [
        (Float(0), true, false), (0.02, false, true), (0.5, false, true), (1, false, false)
    ])
    func anOpaqueShapeBlendsOnlyWhileItFades(fade: Float, opaque: Bool, blended: Bool) {
        #expect(SkyStaticPass.draws(fade: fade, changesPass: true, inBlendedPass: false) == opaque)
        #expect(SkyStaticPass.draws(fade: fade, changesPass: true, inBlendedPass: true) == blended)
    }

    @Test func aBlendedShapeKeepsItsPassUntilItIsHidden() {
        #expect(SkyStaticPass.draws(fade: 0, changesPass: false, inBlendedPass: true))
        #expect(SkyStaticPass.draws(fade: 0.5, changesPass: false, inBlendedPass: true))
        #expect(!SkyStaticPass.draws(fade: 1, changesPass: false, inBlendedPass: true))
    }
}

struct MaterialAlphaFadeTests {
    @Test(arguments: [
        (Float(0), Float(1), Float(0)), (0.5, 1, 0.5), (1, 1, 1), (0.25, 0.5, 0), (0.75, 0.5, 0.5)
    ])
    func aFadeOnlyLowersTheMaterialsAlpha(fade: Float, alpha: Float, lost: Float) {
        #expect(MaterialAlphaFade.lost(fade: fade, materialAlpha: alpha) == lost)
    }
}
