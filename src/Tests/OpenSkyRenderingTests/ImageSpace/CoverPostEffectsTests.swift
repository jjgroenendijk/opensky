// A loading cover or the title backdrop lights its few shapes alone, so the world's
// lighting passes are left out while it shows. Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct CoverPostEffectsTests {
    private static let size = 64
    private static let worldPasses: [PostEffectFlag] = [
        .ambientOcclusion, .indirectLight, .reflection, .volumetricLight
    ]

    private func makeRenderer() throws -> Renderer {
        let device = try #require(OffscreenRendererFixture.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.size, height: Self.size,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.postEffects.ambientOcclusion = true
        renderer.postEffects.indirectLight = true
        renderer.postEffects.reflections = true
        renderer.postEffects.volumetricLight = true
        renderer.postEffects.fxaa = true
        return renderer
    }

    private func flags(_ renderer: Renderer) throws -> UInt32 {
        _ = try OffscreenRendererFixture.render(renderer, width: Self.size, height: Self.size)
        return try #require(renderer.postEffectUniforms(ImageSpaceParameters())).effects
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aCoverLeavesOutTheWorldLightingPasses() throws {
        let renderer = try makeRenderer()
        let world = try flags(renderer)
        for pass in Self.worldPasses {
            #expect(world & UInt32(pass.rawValue) != 0, "\(pass) is off for the world")
        }

        try renderer.setLoadingCover([])
        let covered = try flags(renderer)
        for pass in Self.worldPasses {
            #expect(covered & UInt32(pass.rawValue) == 0, "\(pass) runs under the cover")
        }
        #expect(covered & UInt32(PostEffectFlag.antiAliasing.rawValue) != 0)
    }
}
