// The image-based lens flare through the renderer: the compute passes run when the
// option is on and keep their history from one frame to the next. Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct ImageFlarePassTests {
    private static let size = 64

    private func makeRenderer() throws -> Renderer {
        let device = try #require(OffscreenRendererFixture.device)
        return try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.size, height: Self.size,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theFlareRunsOnlyWhenItsOptionIsOn() throws {
        let renderer = try makeRenderer()
        _ = try OffscreenRendererFixture.render(renderer, width: Self.size, height: Self.size)
        #expect(renderer.imageSpacePass.imageFlare.result == nil)

        renderer.postEffects.imageFlare = true
        _ = try OffscreenRendererFixture.render(renderer, width: Self.size, height: Self.size)
        let result = try #require(renderer.imageSpacePass.imageFlare.result)
        #expect(result.width == 4)
        #expect(result.height == 16)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theHistoryHoldsOnlyForTheNextFrame() throws {
        let renderer = try makeRenderer()
        renderer.postEffects.imageFlare = true
        let pass = renderer.imageSpacePass.imageFlare
        #expect(!pass.historyHolds(frame: renderer.frameIndex))
        _ = try OffscreenRendererFixture.render(renderer, width: Self.size, height: Self.size)
        #expect(pass.historyHolds(frame: renderer.frameIndex))
        #expect(!pass.historyHolds(frame: renderer.frameIndex + 1))
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aBrightPatchStreaksAlongItsRowOnly() throws {
        let renderer = try makeRenderer()
        let device = renderer.device
        let scene = try Self.scene(device: device, brightRows: 28 ..< 36, value: 8)
        let pass = renderer.imageSpacePass.imageFlare
        #expect(pass.prepare(matching: scene, residency: renderer.targetResidency))
        renderer.residencySet.addAllocation(scene)
        renderer.residencySet.commit()
        try Self.submit(device: device, residency: renderer.residencySet) { encoder in
            pass.encode(
                encoder, uniforms: renderer.imageSpacePass.postUniformBuffer.gpuAddress,
                scene: scene, frame: 0
            )
        }
        let result = try #require(pass.result)
        let readback = try TextureReadback(
            device: device, library: ShaderLibraryFixture.library(device: device)
        )
        let pixels = try readback.pixels(of: result, level: 0)
        func red(row: Int) -> UInt8 {
            pixels.rgba[(row * pixels.width + pixels.width / 2) * 4]
        }
        // The patch covers quarter rows 7 and 8; six blurs of radius 2 reach 6 rows further.
        #expect(red(row: 8) > 0)
        #expect(red(row: 0) == 0)
    }

    /// A black frame with full-width rows at `value`, above the threshold of 1.
    private static func scene(
        device: any MTLDevice, brightRows: Range<Int>, value: Float16
    ) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: size, height: size, mipmapped: false
        )
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        var texels = [Float16](repeating: 0, count: size * size * 4)
        for row in brightRows {
            for column in 0 ..< size {
                let base = (row * size + column) * 4
                texels[base] = value
                texels[base + 1] = value
                texels[base + 2] = value
                texels[base + 3] = 1
            }
        }
        texels.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe texture.replace(
                region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                withBytes: base, bytesPerRow: size * 8
            )
        }
        return texture
    }

    private static func submit(
        device: any MTLDevice, residency: any MTLResidencySet,
        _ body: (any MTL4ComputeCommandEncoder) -> Void
    ) throws {
        let queue = try GPUFactory.makeCommandQueue(device: device)
        let commandBuffer = try GPUFactory.makeCommandBuffer(device: device)
        let allocator = try #require(device.makeCommandAllocator())
        let event = try #require(device.makeSharedEvent())
        commandBuffer.beginCommandBuffer(allocator: allocator)
        commandBuffer.useResidencySet(residency)
        let encoder = try #require(commandBuffer.makeComputeCommandEncoder())
        body(encoder)
        encoder.endEncoding()
        commandBuffer.endCommandBuffer()
        queue.commit([commandBuffer])
        queue.signalEvent(event, value: 1)
        #expect(event.wait(untilSignaledValue: 1, timeoutMS: 10000))
    }
}
