// The MetalFX temporal history through the real render loop: a still image stays still, only
// a loading screen or a cut starts the history over, and wind-moved vertices carry motion.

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

    /// A tall pole that sways in the wind like a tree trunk, seen side on.
    private static func swayingPole(device: any MTLDevice) throws -> Renderer {
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 16, halfDepth: 16, height: 360)],
            materials: [Material.fallback],
            skippedShapeCount: 0
        )
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let pole = try RenderModel(device: device, model: model) { _, _ in texture }
        let bounds = try #require(ModelBounds.containing(model: model))
        var placement = RenderPlacement(
            model: pole, transform: matrix_identity_float4x4,
            bounds: bounds.transformed(by: matrix_identity_float4x4)
        )
        placement.treeMotion = TreeMotion(
            sway: 3, swayFrequency: 0.5, leafAmplitude: 0, leafFrequency: 0
        )
        let scene = try RenderScene(merging: [
            DemoScene.build(device: device), RenderScene(instances: [placement])
        ])
        let camera = SceneCamera(
            eye: SIMD3(0, -900, 200), target: SIMD3(0, 0, 180),
            sunDirection: DemoScene.sunDirection, sunColor: DemoScene.sunColor,
            ambientColor: DemoScene.ambientColor
        )
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: width, height: height, scene: scene, camera: camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.frameInput.wind = WindState(direction: SIMD2(1, 0), speed: 1, meanderRange: 0)
        return renderer
    }

    /// Mean colour error over the pixels where the pole's two poses differ.
    private static func meanError(
        _ reference: TexturePixels, _ candidate: TexturePixels, where mask: [Bool]
    ) -> Double {
        var total = 0
        var count = 0
        for (index, inside) in mask.enumerated() where inside {
            for channel in 0 ..< 3 {
                total += abs(
                    Int(reference.rgba[index * 4 + channel])
                        - Int(candidate.rgba[index * 4 + channel])
                )
            }
            count += 3
        }
        return count == 0 ? 0 : Double(total) / Double(count)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aSwayingTreeCarriesItsOwnMotion() async throws {
        let device = try #require(OffscreenRendererFixture.device)
        let renderer = try Self.swayingPole(device: device)
        func time(_ step: Int) -> Float {
            Float(step) / 60
        }
        func frame(_ step: Int) throws -> TexturePixels {
            try TexturePixels(
                width: Self.width, height: Self.height,
                rgba: OffscreenRendererFixture.pixels(of: renderer.renderOffscreen(
                    width: Self.width, height: Self.height, animationTime: time(step)
                ))
            )
        }
        let start = try frame(0)
        let native = try frame(30)
        let mask = (0 ..< Self.width * Self.height).map { pixel in
            (0 ..< 3).contains {
                abs(Int(start.rgba[pixel * 4 + $0]) - Int(native.rgba[pixel * 4 + $0])) > 8
            }
        }
        #expect(mask.count { $0 } > 200, "the pole barely moved")
        renderer.renderScale = .native
        try await renderer.settleUpscaler(width: Self.width, height: Self.height)
        func upscaledEnd(windMotion: Bool) throws -> TexturePixels {
            renderer.upscale.objectMotionEnabled = windMotion
            renderer.resetUpscaleHistory()
            var last = native
            for step in 0 ... 30 {
                last = try frame(step)
            }
            return last
        }
        let withWind = try Self.meanError(native, upscaledEnd(windMotion: true), where: mask)
        let cameraOnly = try Self.meanError(native, upscaledEnd(windMotion: false), where: mask)
        #expect(withWind < cameraOnly, "wind motion \(withWind), camera only \(cameraOnly)")
        #expect(withWind < 6, "mean error \(withWind) of 255 on the swaying pole")
    }
}
