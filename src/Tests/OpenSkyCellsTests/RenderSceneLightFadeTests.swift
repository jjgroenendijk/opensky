// An exterior's light fade from its worldspace's lighting template survives the merge of
// the resident cells into one scene.

import OpenSkyRendering
import simd
import Testing

struct RenderSceneLightFadeTests {
    @Test func aMergedSceneKeepsTheExteriorLightFade() {
        var cell = RenderScene(instances: [])
        cell.exteriorLightFade = SIMD2(2000, 2500)
        let merged = RenderScene(merging: [RenderScene(instances: []), cell])
        #expect(merged.exteriorLightFade == SIMD2(2000, 2500))
        #expect(RenderScene(merging: [RenderScene(instances: [])]).exteriorLightFade == nil)
    }
}
