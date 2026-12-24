// Lit land with a highlight: the specular adds to the stored colour value
// (docs/skyrim/world/terrain.md#snow-ground).

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct LandSpecularRenderTests {
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theHighlightAddsToTheStoredColour() throws {
        let eye = SIMD3<Float>(256, -400, 600)
        // The sun stands opposite the camera, so the land mirrors it into the eye.
        let toEye = simd_normalize(eye - LandQuadRender.point)
        let sunDirection = SIMD3(toEye.x, toEye.y, -toEye.z)
        let sun: Float = 0.3
        let ambient: Float = 0.4
        let colour = try LandQuadRender(
            camera: SceneCamera(
                eye: eye, target: LandQuadRender.point, sunDirection: sunDirection,
                sunColor: .zero, ambientColor: .zero
            ),
            lighting: RenderLighting(
                ambientColor: SIMD3(repeating: ambient), directionalAmbient: .black,
                directionalDirection: sunDirection, directionalColor: SIMD3(repeating: sun),
                fog: nil
            ),
            usesNormalMaps: true
        ).storedColour()
        let diffuse = LandQuadRender.texel * (ambient + sun * toEye.z)
        let expected = (diffuse + sun) * LandQuadRender.outputScale
        #expect(abs(colour.x - expected) < 0.02, "\(colour.x) for \(expected)")
    }
}
