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
        .indirectLight, .reflection, .volumetricLight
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
    func aCoversCameraBringsItsOwnClipPlanes() throws {
        let renderer = try makeRenderer()
        #expect(renderer.clipPlanes == Renderer.worldClipPlanes)
        let planes = CameraClipPlanes(near: 15, far: 20480)
        try renderer.setLoadingScene(LoadingCoverScene(
            placements: [],
            camera: LoadingCoverCamera(
                view: FreeFlyCamera(position: .zero, yaw: 0, pitch: 0),
                horizontalFieldOfView: 0.3, clipPlanes: planes
            )
        ))
        renderer.adoptFrameInput(renderer.frameInput)
        #expect(renderer.clipPlanes == planes)
        #expect(renderer.effects.adoptedClipPlanes == planes)
        try renderer.setLoadingScene(nil)
        #expect(renderer.clipPlanes == Renderer.worldClipPlanes)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aCoversMaterialsRunOnTheTimeSinceItAppeared() throws {
        let renderer = try makeRenderer()
        renderer.advanceLoadingCoverParticles(deltaTime: 3)
        try renderer.setLoadingCover([])
        #expect(renderer.effects.loadingCoverSeconds == 0)
        renderer.advanceLoadingCoverParticles(deltaTime: 0.5)
        try renderer.setLoadingCover([])
        #expect(renderer.effects.loadingCoverSeconds == 0.5, "the same scene runs on")
        try renderer.setLoadingCover(nil)
        #expect(renderer.effects.loadingCoverSeconds == 0)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aCoverLeavesOutTheWorldLightingPasses() throws {
        let renderer = try makeRenderer()
        let world = try flags(renderer)
        #expect(renderer.imageSpacePass.occlusion.runs)
        for pass in Self.worldPasses {
            #expect(world & UInt32(pass.rawValue) != 0, "\(pass) is off for the world")
        }

        try renderer.setLoadingCover([])
        let covered = try flags(renderer)
        #expect(!renderer.imageSpacePass.occlusion.runs)
        for pass in Self.worldPasses {
            #expect(covered & UInt32(pass.rawValue) == 0, "\(pass) runs under the cover")
        }
        #expect(covered & UInt32(PostEffectFlag.antiAliasing.rawValue) != 0)
    }
}
