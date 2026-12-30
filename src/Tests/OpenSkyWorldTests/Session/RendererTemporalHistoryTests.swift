// The MetalFX temporal history through the real render loop: a still image stays still, only
// a loading screen or a cut starts the history over, and wind-moved vertices carry motion.

import Foundation
import Metal
@testable import OpenSkyCells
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

    /// A water plane centred under the demo camera's target.
    private static func waterSession() throws -> GameSession {
        let device = try #require(OffscreenRendererFixture.device)
        let size = TerrainMeshBuilder.cellSize
        var centred = matrix_identity_float4x4
        centred.columns.3 = SIMD4(-size / 2, -size / 2, 0, 1)
        let water = try WaterDrawItem(
            mesh: RenderMesh(device: device, mesh: WaterMeshBuilder.cellPlane()),
            modelMatrix: centred,
            shallowColor: SIMD3(0.2, 0.4, 0.5), deepColor: SIMD3(0.05, 0.1, 0.2),
            reflectionColor: SIMD3(0.6, 0.7, 0.8),
            bounds: ModelBounds(
                min: SIMD3(-size / 2, -size / 2, 0),
                max: SIMD3(size / 2, size / 2, 0)
            )
        )
        return try OffscreenRendererFixture.makeSession(
            device: device, width: width, height: height,
            scene: RenderScene(instances: [], water: [water], sky: SkyParameters()),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
    }

    /// The largest value in the reactive mask of the last upscaled frame.
    private static func largestReactive(_ renderer: Renderer) throws -> UInt8 {
        let device = try #require(OffscreenRendererFixture.device)
        let mask = try #require(renderer.upscale.targets?.reactive)
        let readback = try TextureReadback(
            device: device, library: ShaderLibraryFixture.library(device: device)
        )
        let pixels = try readback.pixels(of: mask, level: 0)
        return stride(from: 0, to: pixels.rgba.count, by: 4).map { pixels.rgba[$0] }.max() ?? 0
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func runningWaterTakesThisFrameAndPausedWaterIsHeld() async throws {
        let gameSession = try Self.waterSession()
        let renderer = gameSession.renderer
        renderer.renderScale = .native
        try await renderer.settleUpscaler(width: Self.width, height: Self.height)
        for step in 0 ..< 3 {
            _ = try renderer.renderOffscreen(
                width: Self.width, height: Self.height, animationTime: Float(step) / 60
            )
        }
        #expect(try Self.largestReactive(renderer) == 255, "running water is not in the mask")
        for _ in 0 ..< 2 {
            _ = try renderer.renderOffscreen(
                width: Self.width, height: Self.height, animationTime: 1
            )
        }
        #expect(try Self.largestReactive(renderer) == 0, "paused water is still in the mask")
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

    /// A tall pole whose faces move out like leaves, seen side on.
    private static func swayingPole(device: any MTLDevice) throws -> Renderer {
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 16, halfDepth: 16, height: 360)],
            materials: [Self.leafMaterial],
            skippedShapeCount: 0
        )
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let pole = try RenderModel(device: device, model: model) { _, _ in texture }
        let bounds = try #require(ModelBounds.containing(model: model))
        var placement = RenderPlacement(
            model: pole, transform: matrix_identity_float4x4,
            bounds: bounds.transformed(by: matrix_identity_float4x4)
        )
        placement.treeMotion = TreeMotion(leafAmplitude: 60, leafFrequency: 5.0 / 9)
        let scene = try RenderScene(merging: [
            DemoScene.build(device: device), RenderScene(instances: [placement])
        ])
        let camera = SceneCamera(
            eye: SIMD3(0, -900, 200), target: SIMD3(0, 0, 180),
            sunDirection: DemoScene.sunDirection, sunColor: DemoScene.sunColor,
            ambientColor: DemoScene.ambientColor
        )
        return try OffscreenRendererFixture.makeRenderer(
            device: device, width: width, height: height, scene: scene, camera: camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
    }

    /// An opaque material whose vertex alpha is a leaf's wind weight.
    private static var leafMaterial: Material {
        var state = MaterialDrawState()
        state.windWeighted = true
        return Material(
            diffuseTexture: nil, normalTexture: nil, uvOffset: .zero, uvScale: SIMD2(1, 1),
            alpha: 1, glossiness: 80, specularColor: SIMD3(1, 1, 1), specularStrength: 1,
            doubleSided: false, alphaBlend: false, alphaTestThreshold: nil, drawState: state
        )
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
        // The leaf swell is near 0 at a clock of 0 and near its first peak 2 s later.
        // From there, half a second takes the pole's leaf wave from 0 to its top.
        func time(_ step: Int) -> Float {
            2 + Float(step) / 60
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
            renderer.motion.objectMotionEnabled = windMotion
            renderer.resetUpscaleHistory()
            var last = native
            for step in 0 ... 30 {
                last = try frame(step)
            }
            return last
        }
        let withWind = try Self.meanError(native, upscaledEnd(windMotion: true), where: mask)
        let cameraOnly = try Self.meanError(native, upscaledEnd(windMotion: false), where: mask)
        // Each face moves along its own normal, so the faces part and open gaps no upscaler
        // fills: the error has no fixed bound, but the wind motion lowers it.
        #expect(withWind < cameraOnly, "wind motion \(withWind), camera only \(cameraOnly)")
    }

    /// The occlusion beside a moving pole, with no upscaler: its history must follow the
    /// pole's own motion, or last frame's shading trails behind it.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func occlusionFollowsAMovingThing() throws {
        let device = try #require(OffscreenRendererFixture.device)
        func end(from first: Int, ownMotion: Bool) throws -> TexturePixels {
            let renderer = try Self.swayingPole(device: device)
            renderer.postEffects.ambientOcclusion = true
            renderer.motion.objectMotionEnabled = ownMotion
            var last: (any MTLTexture)?
            for step in first ... 30 {
                last = try renderer.renderOffscreen(
                    width: Self.width, height: Self.height,
                    animationTime: 2 + Float(step) / 60
                )
            }
            return try TexturePixels(
                width: Self.width, height: Self.height,
                rgba: OffscreenRendererFixture.pixels(of: #require(last))
            )
        }
        // A pole drawn once has no history, so it shows where the shading belongs.
        let fresh = try end(from: 30, ownMotion: true)
        let start = try end(from: 0, ownMotion: true)
        let trailing = try end(from: 0, ownMotion: false)
        let everywhere = [Bool](repeating: true, count: Self.width * Self.height)
        let followed = Self.meanError(fresh, start, where: everywhere)
        let left = Self.meanError(fresh, trailing, where: everywhere)
        #expect(followed < left, "own motion \(followed), camera only \(left)")
    }
}
