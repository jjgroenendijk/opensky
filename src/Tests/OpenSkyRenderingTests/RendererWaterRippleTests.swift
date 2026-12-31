// The ring that a splash starts on the water. Skips without Metal 4.

import OpenSkyEngineTesting
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct RendererWaterRippleTests {
    /// Each splash marks the water as strongly as one step of a wader.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    @MainActor
    func aSplashStartsARingOfAWadersStrength() throws {
        let device = try #require(OffscreenRendererFixture.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: 64, height: 64, scene: RenderScene(instances: []),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.addWaterRipple(at: SIMD3(1, 2, 3))
        #expect(renderer.waterRipples.ripples.map(\.strength) == [WaterRippleField.wakeStrength])
    }
}
