// A quarter-size copy of the scene, blurred across and then down in compute. The bloom
// (docs/skyrim/rendering/image-space-chain.md#bloom), the depth of field
// (docs/skyrim/rendering/post-effects.md#the-games-blur), and the full-screen blur each own one.

import Metal
import OpenSkyRenderResources
import OpenSkyShaderTypes

final class QuarterBlurPass {
    /// The two blur kernels and the label of the targets.
    struct Kernels {
        let across: String
        let down: String
        let label: String
    }

    private let downsample: any MTLComputePipelineState
    private let across: any MTLComputePipelineState
    private let down: any MTLComputePipelineState
    private let argumentTable: any MTL4ArgumentTable
    /// The quarter-size copy, which the blur down then overwrites with the result.
    private var quarter: (any MTLTexture)?
    private var scratch: (any MTLTexture)?
    private let label: String

    /// The blurred copy the composite reads, at a quarter of the size.
    var result: (any MTLTexture)? {
        quarter
    }

    init(_ kernels: Kernels, library: any MTLLibrary, compiler: PipelineCache) throws {
        downsample = try PostHistoryPass.kernel(
            "quarterDownsample", library: library, compiler: compiler
        )
        across = try PostHistoryPass.kernel(kernels.across, library: library, compiler: compiler)
        down = try PostHistoryPass.kernel(kernels.down, library: library, compiler: compiler)
        label = kernels.label
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = BufferIndex.imageSpaceUniforms.rawValue + 1
        table.maxTextureBindCount = PostComputeTextureIndex.output.rawValue + 1
        argumentTable = try compiler.device.makeArgumentTable(descriptor: table)
    }

    /// Makes the targets a quarter of `scene`, rounded up. False when one cannot be made.
    func prepare(matching scene: any MTLTexture, residency: TargetResidency) -> Bool {
        let width = (scene.width + 3) / 4
        let height = (scene.height + 3) / 4
        if let quarter, quarter.width == width, quarter.height == height {
            return true
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        guard
            let first = scene.device.makeTexture(descriptor: descriptor),
            let second = scene.device.makeTexture(descriptor: descriptor)
        else { return false }
        first.label = label + "Quarter"
        second.label = label + "Scratch"
        residency.replace([quarter, scratch].compactMap(\.self), with: [first, second])
        (quarter, scratch) = (first, second)
        return true
    }

    /// The downsample, the blur across, and the blur down. The depth of field's blur reads
    /// `depth` to keep depth steps sharp.
    func encode(
        _ encoder: any MTL4ComputeCommandEncoder, uniforms: UInt64, scene: any MTLTexture,
        depth: (any MTLTexture)? = nil
    ) {
        guard let quarter, let scratch else { return }
        encoder.setArgumentTable(argumentTable)
        argumentTable.setAddress(uniforms, index: BufferIndex.imageSpaceUniforms.rawValue)
        argumentTable.setTexture(scene.gpuResourceID, index: PostComputeTextureIndex.scene.rawValue)
        if let depth {
            argumentTable.setTexture(
                depth.gpuResourceID, index: PostComputeTextureIndex.depth.rawValue
            )
        }
        run(downsample, encoder, from: nil, to: quarter)
        run(across, encoder, from: quarter, to: scratch)
        run(down, encoder, from: scratch, to: quarter)
    }

    private func run(
        _ pipeline: any MTLComputePipelineState, _ encoder: any MTL4ComputeCommandEncoder,
        from source: (any MTLTexture)?, to output: any MTLTexture
    ) {
        if let source {
            argumentTable.setTexture(
                source.gpuResourceID, index: PostComputeTextureIndex.source.rawValue
            )
        }
        argumentTable.setTexture(
            output.gpuResourceID,
            index: PostComputeTextureIndex.output.rawValue
        )
        encoder.setComputePipelineState(pipeline)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: output.width, height: output.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        encoder.barrier(
            afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
    }
}

extension QuarterBlurPass.Kernels {
    static let bloom = Self(across: "bloomBlurAcross", down: "bloomBlurDown", label: "Bloom")
    static let depthOfField = Self(
        across: "focusBlurAcross", down: "focusBlurDown", label: "DepthOfField"
    )
    static let screenBlur = Self(
        across: "screenBlurAcross", down: "screenBlurDown", label: "ScreenBlur"
    )
}
