// Runs one ambient occlusion, volumetric light, or indirect light kernel on textures filled
// from closures, with view depths in world units, and reads the first channel back.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyShaderTypes
import simd
import Testing

struct OcclusionTexels {
    let size: Int
    let texels: [Float]

    subscript(column: Int, row: Int) -> Float {
        texels[row * size + column]
    }
}

@MainActor
struct OcclusionBench {
    typealias Fill = (Int, Int) -> Float

    private static let size = 16
    private static let traceSize = 64
    private static let near: Float = 15

    private let device: any MTLDevice
    private let library: any MTLLibrary
    private let residency: any MTLResidencySet

    init() throws {
        device = try #require(OffscreenRendererFixture.device)
        library = try ShaderLibraryFixture.library(device: device)
        residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
    }

    func blend(
        raw: @escaping Fill, depth: @escaping Fill = { _, _ in 700 },
        motion: @escaping (Int, Int) -> SIMD2<Float> = { _, _ in .zero },
        history: @escaping Fill, historyDepth: Float = 700, holdsHistory: Bool = true
    ) throws -> OcclusionTexels {
        let size = Self.size
        return try run(
            "occlusionBlend", uniforms: Self.uniforms(holdsHistory: holdsHistory),
            output: (size, .rgba8Unorm),
            inputs: [
                .depth: depthTexture(size, depth),
                .source: texture(size, .r32Float) { [raw($0, $1)] },
                .motion: texture(size, .rg16Float) {
                    [Float16(motion($0, $1).x), Float16(motion($0, $1).y)]
                },
                .history: texture(size, .rgba8Unorm) { Self.packed(history($0, $1), historyDepth) }
            ]
        )
    }

    /// `zoom` narrows the 90 degree view.
    func trace(
        depth: @escaping Fill, nearestTap: Float = 0, frame: Int = 1, zoom: Float = 1
    ) throws -> OcclusionTexels {
        let size = Self.traceSize
        let uniforms = Self.uniforms(nearestTap: nearestTap, frame: frame, zoom: zoom)
        let scene = try depthTexture(size, depth)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r32Float, width: size / 2, height: size / 2, mipmapped: true
        )
        descriptor.mipmapLevelCount = 4
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .shared
        let pyramid = try #require(device.makeTexture(descriptor: descriptor))
        try dispatch(
            "occlusionDepthPyramid", size: size / 2, uniforms: uniforms,
            textures: [.depth: scene, .depthPyramid: pyramid]
        )
        return try run(
            "occlusionTrace", uniforms: uniforms, output: (size, .r32Float),
            inputs: [.depth: scene, .depthPyramid: pyramid]
        )
    }

    func blurAcross(value: @escaping Fill, depth: @escaping Fill) throws -> OcclusionTexels {
        let size = Self.size
        let blended = try texture(size, .rgba8Unorm) {
            Self.packed(value($0, $1), depth($0, $1))
        }
        return try run(
            "occlusionBlurAcross", uniforms: Self.uniforms(), output: (size, .r32Float),
            inputs: [.history: blended, .source: blended]
        )
    }

    /// One frame of the volumetric light's apply step on a grid of one value, under the sky.
    func applyLight(
        sum: Float, uniforms: PostEffectUniforms, motion: Float = 0,
        history: @escaping Fill = { _, _ in 0 }
    ) throws -> OcclusionTexels {
        let size = Self.size
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .r16Float
        (descriptor.width, descriptor.height, descriptor.depth) = (2, 2, 4)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        let grid = try #require(device.makeTexture(descriptor: descriptor))
        let cells = [Float16](repeating: Float16(sum), count: 16)
        cells.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe grid.replace(
                region: MTLRegionMake3D(0, 0, 0, 2, 2, 4), mipmapLevel: 0, slice: 0,
                withBytes: base, bytesPerRow: 4, bytesPerImage: 8
            )
        }
        return try run(
            "volumetricLightApply", uniforms: uniforms, output: (size, .r32Float),
            inputs: [
                .depth: texture(size, .depth32Float) { _, _ in [Float(1)] },
                .volumetricGrid: grid,
                .motion: texture(size, .rg16Float) { _, _ in [Float16(motion), 0] },
                .history: texture(size, .rg16Float) { [Float16(history($0, $1)), 0] }
            ]
        )
    }

    /// One frame of the indirect light on a black scene 1 unit ahead, so only its history
    /// gives light. The history lies at the same depth.
    func indirectLight(
        uniforms: PostEffectUniforms, motion: Float, history: @escaping Fill
    ) throws -> OcclusionTexels {
        let size = Self.size
        return try run(
            "indirectLightTrace", uniforms: uniforms, output: (size, .r32Float),
            inputs: [
                .depth: texture(size, .depth32Float) { _, _ in [Float(0.5)] },
                .scene: texture(size, .r32Float) { _, _ in [Float(0)] },
                .normal: texture(size, .r32Float) { _, _ in [Float(1)] },
                .depthPyramid: texture(size, .r32Float) { _, _ in [Float(1)] },
                .motion: texture(size, .rg16Float) { _, _ in [Float16(motion), 0] },
                .history: texture(size, .rgba16Float) {
                    let light = Float16(history($0, $1))
                    return [light, light, light, 0]
                }
            ]
        )
    }

    /// The volumetric light's blur across, with depths given as 1 minus the raw depth.
    func blurLight(value: @escaping Fill, nearShare: @escaping Fill) throws -> OcclusionTexels {
        let size = Self.traceSize
        let applied = try texture(size, .rg32Float) { [value($0, $1), nearShare($0, $1)] }
        return try run(
            "volumetricBlurAcross", uniforms: Self.uniforms(), output: (size, .r32Float),
            inputs: [.history: applied, .source: applied]
        )
    }

    /// The game's uniforms under a square 90 degree view with an infinite far plane.
    private static func uniforms(
        nearestTap: Float = 0, frame: Int = 1, holdsHistory: Bool = false, zoom: Float = 1
    ) -> OcclusionUniforms {
        var projection = matrix_identity_float4x4
        (projection.columns.0.x, projection.columns.1.y) = (zoom, zoom)
        projection.columns.2 = SIMD4(0, 0, -1, -1)
        var uniforms = OcclusionUniforms(
            projection: projection, view: matrix_identity_float4x4,
            depthTerms: SIMD2(-1, -near), armsDepth: 0, frame: frame, holdsHistory: holdsHistory
        )
        uniforms.viewDepth.z = nearestTap
        return uniforms
    }

    private static func packed(_ value: Float, _ depth: Float) -> [UInt8] {
        let cells = min(depth / 7000, 1) * 256
        let channels = [value, cells.rounded(.down) / 256, cells - cells.rounded(.down), 0]
        return channels.map { UInt8(($0 * 255).rounded()) }
    }

    private func depthTexture(_ size: Int, _ fill: @escaping Fill) throws -> any MTLTexture {
        try texture(size, .depth32Float) { [1 - Self.near / fill($0, $1)] }
    }

    private func texture(
        _ size: Int, _ format: MTLPixelFormat, texel: (Int, Int) -> [some BitwiseCopyable]
    ) throws -> any MTLTexture {
        let made = try target(size, format)
        let texels = (0 ..< size * size).flatMap { texel($0 % size, $0 / size) }
        texels.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe made.replace(
                region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                withBytes: base, bytesPerRow: bytes.count / size
            )
        }
        return made
    }

    private func target(_ size: Int, _ format: MTLPixelFormat) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: size, height: size, mipmapped: false
        )
        descriptor.usage = format == .depth32Float ? .shaderRead : [.shaderRead, .shaderWrite]
        descriptor.storageMode = .shared
        return try #require(device.makeTexture(descriptor: descriptor))
    }

    private func run(
        _ kernel: String, uniforms: some BitwiseCopyable,
        output: (size: Int, format: MTLPixelFormat),
        inputs: [PostComputeTextureIndex: any MTLTexture]
    ) throws -> OcclusionTexels {
        let size = output.size
        let result = try target(size, output.format)
        var textures = inputs
        textures[.output] = result
        try dispatch(kernel, size: size, uniforms: uniforms, textures: textures)
        let region = MTLRegionMake2D(0, 0, size, size)
        guard output.format == .rgba8Unorm else {
            var texels = [Float](repeating: 0, count: size * size)
            unsafe result.getBytes(&texels, bytesPerRow: size * 4, from: region, mipmapLevel: 0)
            return OcclusionTexels(size: size, texels: texels)
        }
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        unsafe result.getBytes(&bytes, bytesPerRow: size * 4, from: region, mipmapLevel: 0)
        let first = stride(from: 0, to: bytes.count, by: 4).map { Float(bytes[$0]) / 255 }
        return OcclusionTexels(size: size, texels: first)
    }

    private func dispatch<Uniforms: BitwiseCopyable>(
        _ kernel: String, size: Int, uniforms: Uniforms,
        textures: [PostComputeTextureIndex: any MTLTexture]
    ) throws {
        let pipeline = try device.makeComputePipelineState(
            function: #require(library.makeFunction(name: kernel))
        )
        var uniforms = uniforms
        let buffer = try #require(unsafe device.makeBuffer(
            bytes: &uniforms, length: MemoryLayout<Uniforms>.stride,
            options: .storageModeShared
        ))
        let descriptor = MTL4ArgumentTableDescriptor()
        descriptor.maxBufferBindCount = BufferIndex.postEffectUniforms.rawValue + 1
        descriptor.maxTextureBindCount = PostComputeTextureIndex.motion.rawValue + 1
        let table = try device.makeArgumentTable(descriptor: descriptor)
        table.setAddress(buffer.gpuAddress, index: BufferIndex.postEffectUniforms.rawValue)
        residency.addAllocation(buffer)
        for (index, texture) in textures {
            table.setTexture(texture.gpuResourceID, index: index.rawValue)
            residency.addAllocation(texture)
        }
        residency.commit()
        try ImageFlarePassTests.submit(device: device, residency: residency) { encoder in
            encoder.setArgumentTable(table)
            encoder.setComputePipelineState(pipeline)
            encoder.dispatchThreads(
                threadsPerGrid: MTLSize(width: size, height: size, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
            )
        }
    }
}
