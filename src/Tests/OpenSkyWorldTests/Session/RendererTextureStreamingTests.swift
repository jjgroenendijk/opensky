// A streamed texture through the real render loop: the frame maps its tiles, copies
// its levels in, and draws the same image as the texture uploaded whole. A missing
// mapping reads zero and draws black. Skips without Metal 4.

import Foundation
import Metal
import OpenSkyAssetCache
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyTagsTesting
import OpenSkyWorldFixtures
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct RendererTextureStreamingTests {
    private static let device = OffscreenRendererFixture.device
    private static let hasMetal4Device = OffscreenRendererFixture.hasMetal4Device
    private static let width = 320
    private static let height = 240
    private static let side = 1024
    private static let reference: UInt32 = 0x100

    private static let camera = SceneCamera(
        eye: SIMD3(0, -400, 150),
        target: SIMD3(0, 0, 32),
        sunDirection: DemoScene.sunDirection,
        sunColor: DemoScene.sunColor,
        ambientColor: DemoScene.ambientColor
    )

    /// A gradient across the texture, the same at every level, so any resident level
    /// draws the same, and two tiles mapped to one heap slot draw wrong.
    private static func ready() -> ReadyTexture {
        let levels = Int(log2(Double(side))) + 1
        var bytes = Data()
        for level in 0 ..< levels {
            let size = max(side >> level, 1)
            for row in 0 ..< size {
                for column in 0 ..< size {
                    bytes.append(contentsOf: [
                        UInt8(column * 256 / size), UInt8(row * 256 / size), 60, 255
                    ])
                }
            }
        }
        return ReadyTexture(
            format: .rgba8, width: side, height: side, mipCount: levels, bytes: bytes
        )
    }

    @MainActor
    private static func render(
        texture: any MTLTexture, transform: float4x4 = matrix_identity_float4x4,
        others: [float4x4] = [],
        prepare: (Renderer) -> Void
    ) throws -> [UInt8] {
        let device = try #require(Self.device)
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 64, halfDepth: 64, height: 64)],
            materials: [Material.fallback], skippedShapeCount: 0
        )
        let render = try RenderModel(device: device, model: model) { _, _ in texture }
        let bounds = try #require(ModelBounds.containing(model: model))
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: width, height: height,
            scene: RenderScene(instances: [
                RenderPlacement(
                    model: render, transform: transform,
                    bounds: bounds.transformed(by: transform), referenceFormID: Self.reference
                )
            ] + others.map { other in
                RenderPlacement(
                    model: render,
                    transform: other,
                    bounds: bounds.transformed(by: other)
                )
            }),
            camera: camera, shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        prepare(renderer)
        return try OffscreenRendererFixture.pixels(
            of: renderer.renderOffscreen(width: width, height: height)
        )
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func aStreamedTextureDrawsLikeTheWholeTexture() throws {
        let device = try #require(Self.device)
        let ready = Self.ready()
        let loader = try TextureLoader(device: device)
        let whole = loader.texture(ready: ready, usage: .color, label: "whole")
        var settings = TextureStreamingLoadSettings()
        settings.enabled = true
        let sparse = try #require(loader.sparseTexture(
            ready: ready, usage: .color, label: "streamed", settings: settings
        ))
        let start = sparse.layout.level(fittingWithin: settings.initialSize)
        #expect(start > 0)
        var streamingRenderer: Renderer?
        let streamed = try Self.render(texture: sparse.texture) { renderer in
            streamingRenderer = renderer
            renderer.textureStreaming.enabled = true
            renderer.textureStreaming.mailbox.post(StreamedTextureSeed(
                texture: sparse.texture,
                source: TextureStreamSource(path: "synthetic", usage: .color),
                layout: sparse.layout,
                levels: TextureLevelBytes.levels(of: ready, from: start)
            ))
        }
        let reference = try Self.render(texture: whole) { _ in }
        #expect(OffscreenRendererFixture.litPixelCount(reference) > 100)
        #expect(OffscreenRendererFixture.changedPixels(streamed, reference) == 0)
        let stats = try #require(streamingRenderer).textureStreaming.stats
        #expect(stats.streamedTextures == 1)
        #expect(stats.usedBytes > 0)
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func aMovedInstanceIsMeasuredWhereItDraws() throws {
        let device = try #require(Self.device)
        let texture = try TextureLoader(device: device)
            .texture(ready: Self.ready(), usage: .color, label: "moved")
        let far = MatrixMath.translation(SIMD3(50000, 0, 0))
        var moved: Renderer?
        _ = try Self.render(texture: texture, transform: far) { renderer in
            renderer.frameInput.instancePoses.dynamicDeltas[Self.reference] = far.inverse
            moved = renderer
        }
        let use = try #require(moved?.nearestUses()[ObjectIdentifier(texture)])
        #expect(use.distance < 1000, "measured at \(use.distance), the baked bounds")
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func theNearestOfSeveralInstancesSetsTheUse() throws {
        let device = try #require(Self.device)
        let texture = try TextureLoader(device: device)
            .texture(ready: Self.ready(), usage: .color, label: "shared")
        let far = MatrixMath.translation(SIMD3(50000, 0, 0))
        var shared: Renderer?
        _ = try Self.render(texture: texture, transform: far, others: [matrix_identity_float4x4]) {
            shared = $0
        }
        let use = try #require(shared?.nearestUses()[ObjectIdentifier(texture)])
        #expect(use.distance < 1000, "measured at \(use.distance), the far instance")
    }

    /// A texture whose cell is not in the scene, so only the frame that copies it holds it.
    @MainActor
    private static func post(_ ready: ReadyTexture, to renderer: Renderer) throws
        -> WeakTexture
    {
        let loader = try TextureLoader(device: renderer.device)
        var settings = TextureStreamingLoadSettings()
        settings.enabled = true
        let sparse = try #require(loader.sparseTexture(
            ready: ready, usage: .color, label: "unplaced", settings: settings
        ))
        let start = sparse.layout.level(fittingWithin: settings.initialSize)
        renderer.textureStreaming.mailbox.post(StreamedTextureSeed(
            texture: sparse.texture,
            source: TextureStreamSource(path: "synthetic", usage: .color),
            layout: sparse.layout,
            levels: TextureLevelBytes.levels(of: ready, from: start)
        ))
        return WeakTexture(sparse.texture)
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func anUploadedTextureStaysAliveUntilItsFrameEnds() throws {
        let device = try #require(Self.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.width, height: Self.height,
            scene: RenderScene(instances: []), camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        let log = GPUFrameLog()
        renderer.gpuFrameLog = log
        renderer.textureStreaming.enabled = true
        let ready = Self.ready()
        let posted = try autoreleasepool { try Self.post(ready, to: renderer) }
        try autoreleasepool {
            _ = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        }
        #expect(posted.texture != nil, "freed while its frame could still copy it")
        for _ in 0 ..< 60 {
            try autoreleasepool {
                for _ in 0 ..< 6 {
                    _ = try Self.post(ready, to: renderer)
                }
                _ = try renderer.renderOffscreen(width: Self.width, height: Self.height)
            }
        }
        let report = log.take()
        #expect(report.failedCommits == 0, "\(report.lastFailure ?? "")")
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func aReplacedViewIsHeldForTheFramesThatReadIt() throws {
        let device = try #require(Self.device)
        let ready = Self.ready()
        var settings = TextureStreamingLoadSettings()
        settings.enabled = true
        let sparse = try #require(TextureLoader(device: device).sparseTexture(
            ready: ready, usage: .color, label: "lowered", settings: settings
        ))
        var made: Renderer?
        _ = try Self.render(texture: sparse.texture) { renderer in
            made = renderer
            renderer.textureStreaming.enabled = true
            renderer.textureStreaming.mailbox.post(StreamedTextureSeed(
                texture: sparse.texture,
                source: TextureStreamSource(path: "synthetic", usage: .color),
                layout: sparse.layout,
                levels: TextureLevelBytes.levels(of: ready, from: 0)
            ))
        }
        let renderer = try #require(made)
        let entry = try #require(
            renderer.textureStreaming.entries[ObjectIdentifier(sparse.texture)]
        )
        let view = try #require(entry.view)
        renderer.lower(entry, to: entry.layout.floorLevel)
        #expect(entry.view == nil)
        let held = renderer.textureStreaming.inFlight.flatMap(\.textures)
        #expect(held.contains { $0 === view })
        for _ in 0 ..< 2 {
            _ = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        }
        let later = renderer.textureStreaming.inFlight.flatMap(\.textures)
        #expect(!later.contains { $0 === view })
    }
}

private struct WeakTexture {
    weak var texture: (any MTLTexture)?

    init(_ texture: any MTLTexture) {
        self.texture = texture
    }
}
