// A screen effect traced in compute between the scene copy and the composite, blended
// with last frame, and optionally blurred: ambient occlusion, indirect light, and the
// volumetric light's apply step (docs/skyrim/rendering/post-effects.md).

public import Metal
import OpenSkyRenderResources
import OpenSkyShaderTypes

/// The kernel names of one pass and the formats of its targets.
struct PostHistoryKernels {
    let label: String
    let trace: String
    /// The horizontal and vertical blur, or nil to read the trace as it is.
    let blurs: (horizontal: String, vertical: String)?
    let historyFormat: MTLPixelFormat
    let resultFormat: MTLPixelFormat
    /// The targets hold one pixel per this many scene pixels, on each axis.
    let pixelStep: Int

    static let occlusion = Self(
        label: "Occlusion", trace: "occlusionTrace",
        blurs: ("occlusionBlurHorizontal", "occlusionBlurVertical"),
        historyFormat: .rg16Float, resultFormat: .r16Float, pixelStep: 1
    )
    static let indirectLight = Self(
        label: "IndirectLight", trace: "indirectLightTrace",
        blurs: ("indirectBlurHorizontal", "indirectBlurVertical"),
        historyFormat: .rgba16Float, resultFormat: .rgba16Float, pixelStep: 1
    )
    /// The game traces the reflection at half size and does not blur it.
    static let reflection = Self(
        label: "Reflection", trace: "reflectionTrace", blurs: nil,
        historyFormat: .rgba16Float, resultFormat: .rgba16Float, pixelStep: 2
    )
    /// The game blurs the applied light depth-aware, across and down; its weights are not
    /// known, so it shares the occlusion blur.
    static let volumetricLight = Self(
        label: "VolumetricLight", trace: "volumetricLightApply",
        blurs: ("occlusionBlurHorizontal", "occlusionBlurVertical"),
        historyFormat: .rg16Float, resultFormat: .r16Float, pixelStep: 1
    )
}

/// One pass's kernels, their binding table, and the targets they keep between frames.
final class PostHistoryPass {
    let kernels: PostHistoryKernels
    let trace: any MTLComputePipelineState
    let blurs: (horizontal: any MTLComputePipelineState, vertical: any MTLComputePipelineState)?
    let argumentTable: any MTL4ArgumentTable
    /// The traced value and its depth per pixel; the two swap each frame.
    private var history: [any MTLTexture] = []
    private var scratch: any MTLTexture?
    private var blurred: any MTLTexture?
    /// What the composite reads: the blurred trace, or the trace itself.
    private(set) var result: any MTLTexture?
    private var current = 0
    /// The frame that last traced, so a skipped frame does not blend stale history.
    private var lastTracedFrame: Int?

    init(_ kernels: PostHistoryKernels, library: any MTLLibrary, compiler: PipelineCache) throws {
        self.kernels = kernels
        trace = try Self.kernel(kernels.trace, library: library, compiler: compiler)
        blurs = try kernels.blurs.map {
            try (
                Self.kernel($0.horizontal, library: library, compiler: compiler),
                Self.kernel($0.vertical, library: library, compiler: compiler)
            )
        }
        let table = MTL4ArgumentTableDescriptor()
        table.maxBufferBindCount = BufferIndex.postEffectUniforms.rawValue + 1
        table.maxTextureBindCount = PostComputeTextureIndex.volumetricGrid.rawValue + 1
        argumentTable = try compiler.device.makeArgumentTable(descriptor: table)
    }

    static func kernel(
        _ name: String,
        library: any MTLLibrary,
        compiler: PipelineCache
    ) throws -> any MTLComputePipelineState {
        let function = MTL4LibraryFunctionDescriptor()
        function.name = name
        function.library = library
        let descriptor = MTL4ComputePipelineDescriptor()
        descriptor.computeFunctionDescriptor = function
        descriptor.label = name
        return try compiler.makeComputePipelineState(descriptor: descriptor)
    }

    /// Whether last frame's trace is in the history; false after a resize or a gap.
    func historyHolds(frame: Int) -> Bool {
        lastTracedFrame == frame - 1 && history.count == 2
    }

    /// Makes the targets match `target`. False when a texture cannot be made.
    func prepare(matching target: any MTLTexture, residency: TargetResidency) -> Bool {
        let size = MTLSize(
            width: max(target.width / kernels.pixelStep, 1),
            height: max(target.height / kernels.pixelStep, 1), depth: 1
        )
        if
            let first = history.first, first.width == size.width,
            first.height == size.height, history.count == 2
        {
            return true
        }
        let old = history + [scratch, blurred].compactMap(\.self)
        let label = kernels.label
        guard
            let first = Self.target(target.device, size, kernels.historyFormat, label + "HistoryA"),
            let second = Self.target(target.device, size, kernels.historyFormat, label + "HistoryB")
        else { return false }
        var made = [first, second]
        if kernels.blurs != nil {
            guard
                let pass = Self.target(
                    target.device,
                    size,
                    kernels.resultFormat,
                    label + "BlurScratch"
                ),
                let final = Self.target(target.device, size, kernels.resultFormat, label + "Result")
            else { return false }
            (scratch, blurred) = (pass, final)
            made += [pass, final]
        } else {
            (scratch, blurred) = (nil, nil)
        }
        history = [first, second]
        residency.replace(old, with: made)
        lastTracedFrame = nil
        return true
    }

    private static func target(
        _ device: any MTLDevice,
        _ size: MTLSize,
        _ format: MTLPixelFormat,
        _ label: String
    ) -> any MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: size.width, height: size.height, mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.label = label
        return texture
    }

    /// Encodes the trace, and the two blurs when the pass has them, for `frame`.
    /// `afterTrace` runs between the trace and the blurs, to time them apart.
    func encode(
        _ encoder: any MTL4ComputeCommandEncoder,
        inputs: PostHistoryInputs,
        frame: Int,
        afterTrace: () -> Void = {}
    ) {
        guard history.count == 2 else { return }
        let traced = history[current]
        let previous = history[1 - current]
        let table = argumentTable
        encoder.setArgumentTable(table)
        table.setAddress(inputs.uniforms, index: BufferIndex.postEffectUniforms.rawValue)
        table.setTexture(inputs.depth.gpuResourceID, index: PostComputeTextureIndex.depth.rawValue)
        table.setTexture(inputs.scene.gpuResourceID, index: PostComputeTextureIndex.scene.rawValue)
        table.setTexture(previous.gpuResourceID, index: PostComputeTextureIndex.history.rawValue)
        table.setTexture(traced.gpuResourceID, index: PostComputeTextureIndex.output.rawValue)
        if let normals = inputs.normals, let depthPyramid = inputs.depthPyramid {
            table.setTexture(normals.gpuResourceID, index: PostComputeTextureIndex.normal.rawValue)
            table.setTexture(
                depthPyramid.gpuResourceID, index: PostComputeTextureIndex.depthPyramid.rawValue
            )
        }
        if let grid = inputs.volumetricGrid {
            table.setTexture(
                grid.gpuResourceID,
                index: PostComputeTextureIndex.volumetricGrid.rawValue
            )
        }
        dispatch(encoder, trace, size: traced)
        afterTrace()
        result = traced
        if let blurs, let scratch, let blurred {
            table.setTexture(traced.gpuResourceID, index: PostComputeTextureIndex.history.rawValue)
            table.setTexture(traced.gpuResourceID, index: PostComputeTextureIndex.source.rawValue)
            table.setTexture(scratch.gpuResourceID, index: PostComputeTextureIndex.output.rawValue)
            dispatch(encoder, blurs.horizontal, size: traced)
            table.setTexture(scratch.gpuResourceID, index: PostComputeTextureIndex.source.rawValue)
            table.setTexture(blurred.gpuResourceID, index: PostComputeTextureIndex.output.rawValue)
            dispatch(encoder, blurs.vertical, size: traced)
            result = blurred
        }
        current = 1 - current
        lastTracedFrame = frame
    }

    /// One pass over every pixel; a barrier keeps the next pass behind it.
    private func dispatch(
        _ encoder: any MTL4ComputeCommandEncoder,
        _ pipeline: any MTLComputePipelineState,
        size: any MTLTexture
    ) {
        encoder.setComputePipelineState(pipeline)
        encoder.dispatchThreads(
            threadsPerGrid: MTLSize(width: size.width, height: size.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        encoder.barrier(
            afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch,
            visibilityOptions: .device
        )
    }
}

/// What the trace reads: this frame's uniforms, the scene copies, the normals, the depth
/// pyramid, and the volumetric light grid when it was filled.
struct PostHistoryInputs {
    let uniforms: UInt64
    let depth: any MTLTexture
    let scene: any MTLTexture
    let normals: (any MTLTexture)?
    let depthPyramid: (any MTLTexture)?
    let volumetricGrid: (any MTLTexture)?
}
