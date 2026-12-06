// The MetalFX temporal history through the real render loop: a still image stays still, and
// only a loading screen or a cut starts the history over.

import Foundation
import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyTagsTesting
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct RendererTemporalHistoryTests {
    private static let width = 480
    private static let height = 320

    private static func makeSession() throws -> GameSession {
        let device = try #require(OffscreenRendererFixture.device)
        return try OffscreenRendererFixture.makeSession(
            device: device, width: width, height: height, scene: DemoScene.build(device: device),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
    }

    private static func frame(_ renderer: Renderer) throws -> TexturePixels {
        try TexturePixels(
            width: width, height: height,
            rgba: OffscreenRendererFixture.pixels(
                of: renderer.renderOffscreen(width: width, height: height)
            )
        )
    }

    /// The share of pixels with a colour channel more than 8 of 255 apart.
    private static func changedShare(_ lhs: TexturePixels, _ rhs: TexturePixels) -> Double {
        var changed = 0
        for pixel in stride(from: 0, to: lhs.rgba.count, by: 4) {
            let differs = (0 ..< 3).contains {
                abs(Int(lhs.rgba[pixel + $0]) - Int(rhs.rgba[pixel + $0])) > 8
            }
            changed += differs ? 1 : 0
        }
        return Double(changed) / Double(lhs.rgba.count / 4)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aStillImageStaysStill() async throws {
        let gameSession = try Self.makeSession()
        let renderer = gameSession.renderer
        renderer.renderScale = .native
        try await renderer.settleUpscaler(width: Self.width, height: Self.height)
        var frames: [TexturePixels] = []
        for index in 0 ..< 32 {
            let frame = try Self.frame(renderer)
            if index >= 24 {
                frames.append(frame)
            }
        }
        for (earlier, later) in zip(frames, frames.dropFirst()) {
            let share = Self.changedShare(earlier, later)
            #expect(share < 0.001, "\(share * 100)% of the pixels changed between frames")
        }
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func eachResetNamesItsCause() async throws {
        let gameSession = try Self.makeSession()
        let renderer = gameSession.renderer
        renderer.renderScale = .native
        try await renderer.settleUpscaler(width: Self.width, height: Self.height)
        _ = try Self.frame(renderer)
        let before = renderer.upscale.historyResetCauses
        gameSession.freeFlyCamera.position += SIMD3(2000, 0, 0)
        _ = try Self.frame(renderer)
        renderer.resetUpscaleHistory()
        _ = try Self.frame(renderer)
        _ = try Self.frame(renderer)
        let after = renderer.upscale.historyResetCauses
        #expect(after[.cameraCut, default: 0] == before[.cameraCut, default: 0] + 1)
        #expect(after[.requested, default: 0] == before[.requested, default: 0] + 1)
        #expect(renderer.upscale.status.historyResetCauses == after)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func onlyALoadingScreenResetsTheHistoryNotStreaming() async throws {
        let gameSession = try Self.makeSession()
        let renderer = gameSession.renderer
        renderer.renderScale = .native
        try await renderer.settleUpscaler(width: Self.width, height: Self.height)
        _ = try Self.frame(renderer)
        let before = renderer.upscale.historyResets
        // A streamed cell swaps the scene; the game keeps its history through it.
        let streamed = renderer.scene
        renderer.scene = streamed
        _ = try Self.frame(renderer)
        #expect(renderer.upscale.historyResets == before)
        try renderer.setLoadingCover([])
        _ = try Self.frame(renderer)
        try renderer.setLoadingCover(nil)
        _ = try Self.frame(renderer)
        #expect(renderer.upscale.historyResetCauses[.loadingScreen] == 2)
        #expect(renderer.upscale.historyResets == before + 2)
    }
}
