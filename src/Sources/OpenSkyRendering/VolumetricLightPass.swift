// The volumetric light grid: the light summed along the view ray through each screen
// column, in slices even in `depth ^ range`, as the game builds it before the composite
// reads it per pixel (docs/skyrim/rendering/post-effects.md#volumetric-light).

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes

final class VolumetricLightPass {
    private let kernel: any MTLComputePipelineState
    private let argumentTable: any MTL4ArgumentTable
    private(set) var grid: (any MTLTexture)?
    var drift = VolumetricLightDrift(seed: 1)

    init(library: any MTLLibrary, compiler: PipelineCache) throws {
        kernel = try PostHistoryPass.kernel(
            "volumetricLightGrid", library: library, compiler: compiler
        )
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = BufferIndex.postEffectUniforms.rawValue + 1
        table.maxTextureBindCount = PostComputeTextureIndex.shadowMap.rawValue + 1
        table.maxSamplerStateBindCount = SamplerIndex.shadowCompare.rawValue + 1
        argumentTable = try compiler.device.makeArgumentTable(descriptor: table)
    }

    /// Makes the grid the size the quality asks for. False when it cannot be made.
    func prepare(
        _ size: VolumetricLightGrid, device: any MTLDevice, residency: TargetResidency
    ) -> Bool {
        if
            let grid, grid.width == size.width, grid.height == size.height,
            grid.depth == size.slices
        {
            return true
        }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .r16Float
        descriptor.width = size.width
        descriptor.height = size.height
        descriptor.depth = size.slices
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        guard let made = device.makeTexture(descriptor: descriptor) else { return false }
        made.label = "VolumetricLightGrid"
        residency.replace(grid.map { [$0] } ?? [], with: [made])
        grid = made
        return true
    }

    /// Fills the grid from the sun cascades. It reads no scene texture.
    func encode(_ encoder: any MTL4ComputeCommandEncoder, inputs: VolumetricLightInputs) {
        guard let grid else { return }
        encoder.setArgumentTable(argumentTable)
        argumentTable.setAddress(inputs.frameUniforms, index: BufferIndex.frameUniforms.rawValue)
        argumentTable.setAddress(inputs.uniforms, index: BufferIndex.postEffectUniforms.rawValue)
        argumentTable.setTexture(
            inputs.shadowMap.gpuResourceID, index: PostComputeTextureIndex.shadowMap.rawValue
        )
        argumentTable.setSamplerState(
            inputs.shadowSampler.gpuResourceID, index: SamplerIndex.shadowCompare.rawValue
        )
        argumentTable.setTexture(grid.gpuResourceID, index: PostComputeTextureIndex.output.rawValue)
        encoder.setComputePipelineState(kernel)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: grid.width, height: grid.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
    }
}

/// What the grid reads: this frame's uniforms and the sun cascades.
struct VolumetricLightInputs {
    let frameUniforms: UInt64
    let uniforms: UInt64
    let shadowMap: any MTLTexture
    let shadowSampler: any MTLSamplerState
}
