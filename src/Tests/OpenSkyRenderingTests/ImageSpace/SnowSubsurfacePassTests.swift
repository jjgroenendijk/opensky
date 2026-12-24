// The snow subsurface pass darkens the mid tones of snow and leaves every other pixel alone.
// Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct SnowSubsurfacePassTests {
    private static let size = 16
    /// The scale each surface shader ends with, in the stored colour values.
    private static let outputScale: Float = 0.8333333

    @Test func aSceneWithoutSnowSkipsThePass() {
        #expect(!RenderScene(instances: []).drawsSnow)
    }

    /// The alpha of full snow with a sheen of `sheen`, as SnowShading.h packs it.
    private static func packed(sheen: Float) -> Float16 {
        Float16(bitPattern: 0x8000 | 123 << 8 | UInt16((sheen / 1.2 * 255).rounded()))
    }

    /// A flat grey 0.5 under white sunlight becomes 0.4 in the game's stored values. The sheen
    /// comes on top, and the alpha keeps the plain mask.
    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: [Float(0), 0.2]
    )
    func snowDarkensAndTheRestStays(sheen: Float) throws {
        let device = try #require(OffscreenRendererFixture.device)
        let library = try ShaderLibraryFixture.library(device: device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.size, height: Self.size, shaderLibrary: library
        )
        let grey = Float16(pow(0.5 * Self.outputScale, 2.2))
        let scene = try Self.texture(device, .rgba16Float) { column, _ in
            // The left half is full snow.
            [grey, grey, grey, column < Self.size / 2 ? Self.packed(sheen: sheen) : 1]
        }
        let depth = try Self.texture(device, .depth32Float) { _, _ in [Float(0.5)] }
        let target = try Self.texture(device, .rgba16Float) { _, _ in [Float16(0), 0, 0, 0] }
        var uniforms = FrameUniforms()
        // View depth 100: 50 / (0.5 + 0).
        uniforms.sceneDepthUnproject = SIMD4(0, 50, 0, 0)
        uniforms.grassLight = SIMD4(1, 1, 1, 1)
        let buffer = try #require(unsafe device.makeBuffer(
            bytes: &uniforms, length: MemoryLayout<FrameUniforms>.stride,
            options: .storageModeShared
        ))
        let pass = renderer.imageSpacePass.snowSubsurface
        #expect(pass.prepare(matching: target, residency: renderer.targetResidency))
        renderer.residencySet.addAllocations([scene, depth, target, buffer])
        renderer.residencySet.commit()
        try ImageFlarePassTests.submit(device: device, residency: renderer.residencySet) {
            pass.encode(
                $0, frameUniforms: buffer.gpuAddress, inputs: (scene, depth), target: target
            )
        }
        let snow = Self.stored(target, column: 1)
        #expect(abs(snow - 0.4 - sheen) < 0.01)
        #expect(Self.texel(target, column: 1)[3] == -1)
        #expect(Self.texel(target, column: Self.size - 2)[3] == 1)
        #expect(abs(Self.stored(target, column: Self.size - 2) - 0.5) < 0.01)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aTargetWithoutFloatAlphaHoldsNoMask() throws {
        let device = try #require(OffscreenRendererFixture.device)
        let library = try ShaderLibraryFixture.library(device: device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.size, height: Self.size, shaderLibrary: library
        )
        let target = try Self.texture(device, .bgra8Unorm_srgb) { _, _ in [UInt8(0), 0, 0, 0] }
        let pass = renderer.imageSpacePass.snowSubsurface
        #expect(!pass.prepare(matching: target, residency: renderer.targetResidency))
    }

    /// The red of one pixel in the game's stored values, before the output scale.
    private static func stored(_ texture: any MTLTexture, column: Int) -> Float {
        pow(Float(texel(texture, column: column)[0]), 1 / 2.2) / outputScale
    }

    private static func texel(_ texture: any MTLTexture, column: Int) -> [Float16] {
        var texel = [Float16](repeating: 0, count: 4)
        unsafe texture.getBytes(
            &texel, bytesPerRow: size * 8,
            from: MTLRegionMake2D(column, size / 2, 1, 1), mipmapLevel: 0
        )
        return texel
    }

    private static func texture<Channel: BitwiseCopyable>(
        _ device: any MTLDevice, _ format: MTLPixelFormat, texel: (Int, Int) -> [Channel]
    ) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: size, height: size, mipmapped: false
        )
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        let made = try #require(device.makeTexture(descriptor: descriptor))
        var texels: [Channel] = []
        for row in 0 ..< size {
            for column in 0 ..< size {
                texels += texel(column, row)
            }
        }
        texels.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe made.replace(
                region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                withBytes: base, bytesPerRow: bytes.count / size
            )
        }
        return made
    }
}
