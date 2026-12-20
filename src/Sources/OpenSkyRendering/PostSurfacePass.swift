// The world normal of each pixel and the depth pyramid, built from the scene depth once a
// frame. The ambient occlusion and indirect light traces read the normals, so a tap reads
// one texel instead of rebuilding its normal from four depth reads. A far indirect light
// tap reads the pyramid, as in the game (docs/skyrim/rendering/post-effects.md#indirect-light).

import Metal
import OpenSkyRenderResources
import OpenSkyShaderTypes

final class PostSurfacePass {
    /// Pyramid levels 1 to 4: a half to a sixteenth of the size.
    static let pyramidLevels = 4

    private let kernel: any MTLComputePipelineState
    private let argumentTable: any MTL4ArgumentTable
    private(set) var normals: (any MTLTexture)?
    private(set) var depthPyramid: (any MTLTexture)?

    init(library: any MTLLibrary, compiler: PipelineCache) throws {
        kernel = try PostHistoryPass.kernel("postSurface", library: library, compiler: compiler)
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = BufferIndex.postEffectUniforms.rawValue + 1
        table.maxTextureBindCount = PostComputeTextureIndex.depthPyramid.rawValue + 1
        argumentTable = try compiler.device.makeArgumentTable(descriptor: table)
    }

    /// Makes the targets match `target`. False when a texture cannot be made.
    func prepare(matching target: any MTLTexture, residency: TargetResidency) -> Bool {
        if let normals, normals.width == target.width, normals.height == target.height {
            return true
        }
        let normalDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: target.width, height: target.height,
            mipmapped: false
        )
        let pyramidDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r32Float, width: max(target.width / 2, 1),
            height: max(target.height / 2, 1), mipmapped: true
        )
        pyramidDescriptor.mipmapLevelCount = min(
            Self.pyramidLevels, pyramidDescriptor.mipmapLevelCount
        )
        for descriptor in [normalDescriptor, pyramidDescriptor] {
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
        }
        guard
            let madeNormals = target.device.makeTexture(descriptor: normalDescriptor),
            let madePyramid = target.device.makeTexture(descriptor: pyramidDescriptor)
        else { return false }
        madeNormals.label = "PostNormals"
        madePyramid.label = "PostDepthPyramid"
        residency.replace(
            [normals, depthPyramid].compactMap(\.self), with: [madeNormals, madePyramid]
        )
        normals = madeNormals
        depthPyramid = madePyramid
        return true
    }

    /// Writes the normals and the pyramid; a barrier keeps the traces behind it.
    func encode(_ encoder: any MTL4ComputeCommandEncoder, uniforms: UInt64, depth: any MTLTexture) {
        guard let normals, let depthPyramid else { return }
        encoder.setArgumentTable(argumentTable)
        argumentTable.setAddress(uniforms, index: BufferIndex.postEffectUniforms.rawValue)
        argumentTable.setTexture(depth.gpuResourceID, index: PostComputeTextureIndex.depth.rawValue)
        argumentTable.setTexture(
            normals.gpuResourceID, index: PostComputeTextureIndex.output.rawValue
        )
        argumentTable.setTexture(
            depthPyramid.gpuResourceID, index: PostComputeTextureIndex.depthPyramid.rawValue
        )
        encoder.setComputePipelineState(kernel)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: normals.width, height: normals.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        encoder.barrier(
            afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
    }
}
